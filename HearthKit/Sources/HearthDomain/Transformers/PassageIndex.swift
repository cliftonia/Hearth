import Foundation
import HearthCore

/// A passage of a reference file whose meaning is close to what was asked.
struct PassageHit: Hashable, Sendable {
    let documentID: AttachedDocument.ID
    /// Where the passage stands among the file's passages, counting from zero.
    let place: Int
    /// How close, from -1 to 1: the cosine of the angle between the two vectors.
    let score: Float
}

/// What the passages of the projects' reference files mean, as the vectors an embedding model made of them, for
/// giving a chat the passages nearest in meaning to its question when the files are too long to give whole.
///
/// It is the chats' index (`MeaningIndex`) over again for files: the same vectors of length one kept as bytes, the
/// same fingerprint, and no words at all. A file is cut into passages by `PassageFinder`, and its passages are read
/// from the first on, so what is kept of a file is how many passages it has and the vectors of those read so far.
struct PassageIndex: Sendable, Equatable {
    // How passages are chosen for a question. These are first values, reasoned from the trials made for the chats'
    // index and not yet tried against a real server with real books: they are kept together here to be changed
    // by trial.

    /// The most passages looked at for one question, nearest first, before they are fitted to the prompt's
    /// allowance: four times what the allowance holds of whole passages, so that the share kept for each file
    /// still leaves enough to fill it.
    static let candidateLimit = 4 * PromptBuilder.maximumProjectDocumentsLength / PassageFinder().passageLength
    /// What a passage must better to be given at all. It is low, and fixed: the nearest passages are taken in
    /// order, not measured against the rest as chats are, since among the pages of one book every passage is
    /// somewhat alike and the mean says little.
    static let scoreFloor: Float = 0.15
    /// The most of the allowance one file may fill while other files have passages to give, so that one book
    /// cannot crowd out the rest: half.
    static let largestShare = 0.5

    /// What was read of one file.
    struct File: Sendable, Equatable {
        /// What the file's text came to when it was read (`MeaningVector.fingerprint`); a file whose text comes to
        /// something else since is read again.
        let fingerprint: UInt64
        /// How many passages the text is cut into.
        let passageCount: Int
        /// The vectors of the passages read so far, from the first, one after another, each of the index's length.
        /// A passage nothing could be made of has a vector of zeros, which is like nothing.
        let vectors: [Int8]
    }

    /// The embedding model the vectors were made with, by the server's name for it.
    let model: String
    /// What the address of the chat server the vectors were made on comes to (`MeaningVector.server`), as the
    /// chats' index keeps it. Never the address itself.
    let server: UInt64
    /// How many numbers a vector has; 0 until the first passage is read.
    private(set) var dimension: Int
    private(set) var files: [AttachedDocument.ID: File]

    /// An index with nothing read, for the given model on the given server.
    init(model: String, server: UInt64) {
        self.init(model: model, server: server, dimension: 0, files: [:])
    }

    init(model: String, server: UInt64, dimension: Int, files: [AttachedDocument.ID: File]) {
        self.model = model
        self.server = server
        self.dimension = dimension
        self.files = files
    }

    /// Whether the vectors were made by the given model on the chat server at the given address.
    func isMadeBy(model: String, baseURL: URL) -> Bool {
        self.model == model && server == MeaningVector.server(at: baseURL)
    }

    /// How many passages of a file have been read, if its text still comes to the given fingerprint; none otherwise.
    func readCount(of id: AttachedDocument.ID, fingerprint: UInt64) -> Int {
        guard let file = files[id], file.fingerprint == fingerprint, dimension > 0 else {
            return 0
        }
        return file.vectors.count / dimension
    }

    /// Whether every passage of a file has been read, as its text stands.
    func isWhole(_ id: AttachedDocument.ID, fingerprint: UInt64) -> Bool {
        guard let file = files[id], file.fingerprint == fingerprint, dimension > 0 || file.passageCount == 0 else {
            return false
        }
        return file.vectors.count == file.passageCount * dimension
    }

    // MARK: Changing

    /// Takes in what was read of a file, in place of whatever was kept of it. The first vectors taken in settle how
    /// long a vector is; a file whose vectors are of another length is not taken in, and `false` is given.
    @discardableResult
    mutating func set(_ file: File, for id: AttachedDocument.ID, vectorLength: Int) -> Bool {
        if !file.vectors.isEmpty {
            guard vectorLength > 0, file.vectors.count.isMultiple(of: vectorLength), file.vectors.count <= file.passageCount * vectorLength,
                  dimension == 0 || dimension == vectorLength else {
                return false
            }
            dimension = vectorLength
        }
        files[id] = file
        return true
    }

    /// Lets go of every file but those given, and says whether any went.
    mutating func keep(only ids: Set<AttachedDocument.ID>) -> Bool {
        let count = files.count
        files = files.filter { ids.contains($0.key) }
        return files.count != count
    }

    /// Lets go of one file, and says whether it was kept.
    mutating func remove(_ id: AttachedDocument.ID) -> Bool {
        files.removeValue(forKey: id) != nil
    }

    // MARK: Searching

    /// The passages of the given files nearest in meaning to the given vector, nearest first, leaving out those at
    /// or under `scoreFloor`. Nothing for a vector of another length than the index's.
    func nearest(to query: [Float], among ids: [AttachedDocument.ID], limit: Int = PassageIndex.candidateLimit) -> [PassageHit] {
        guard dimension > 0, query.count == dimension, let unit = MeaningVector.unit(query) else {
            return []
        }
        let found = Set(ids).compactMap { id in files[id].map { (id: id, file: $0) } }.filter { !$0.file.vectors.isEmpty }
        let mostRows = found.map { $0.file.vectors.count / dimension }.max() ?? 0
        var rows = [Float](repeating: 0, count: mostRows * dimension)
        var scores = [Float](repeating: 0, count: mostRows)
        var hits: [PassageHit] = []
        for (id, file) in found {
            let count = MeaningVector.score(file.vectors, against: unit, rows: &rows, scores: &scores)
            for place in 0..<count where scores[place] / MeaningVector.scale > Self.scoreFloor {
                hits.append(PassageHit(documentID: id, place: place, score: scores[place] / MeaningVector.scale))
            }
        }
        // Passages that score alike are ordered by their file and place, so that the order is the same each time.
        return Array(hits.sorted { first, second in
            if first.score != second.score {
                return first.score > second.score
            }
            return (first.documentID.rawValue.uuidString, first.place) < (second.documentID.rawValue.uuidString, second.place)
        }.prefix(limit))
    }

    /// Fits passages to an allowance of characters, taking them in the order given, nearest first. A passage too
    /// long for the room left is passed over for a shorter one that fits. While more than one file has passages
    /// to give, no file fills more than `largestShare` of the allowance; room still left once every passage has
    /// been weighed so is then given to those passed over for their file's share, in the same order.
    ///
    /// - Returns: The passages chosen, in the order they were chosen.
    static func fit(_ passages: [DocumentPassage], allowance: Int) -> [DocumentPassage] {
        let fileCount = Set(passages.map(\.documentID)).count
        let share = fileCount > 1 ? Int(Double(allowance) * largestShare) : allowance
        var chosen: [DocumentPassage] = []
        var room = allowance
        var used: [AttachedDocument.ID: Int] = [:]
        var passedOver: [DocumentPassage] = []
        for passage in passages where passage.text.count <= room {
            guard used[passage.documentID, default: 0] + passage.text.count <= share else {
                passedOver.append(passage)
                continue
            }
            chosen.append(passage)
            room -= passage.text.count
            used[passage.documentID, default: 0] += passage.text.count
        }
        for passage in passedOver where passage.text.count <= room {
            chosen.append(passage)
            room -= passage.text.count
        }
        return chosen
    }
}
