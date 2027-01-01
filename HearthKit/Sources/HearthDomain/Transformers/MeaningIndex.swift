import Accelerate
import Foundation
import HearthCore

/// How much of the chats has been read into the index of meanings.
public struct MeaningIndexProgress: Hashable, Sendable {
    /// The messages read so far.
    public let read: Int
    /// The messages there are to read, those already read among them.
    public let total: Int

    public init(read: Int, total: Int) {
        self.read = read
        self.total = total
    }
}

/// A message whose meaning is close to what was searched for.
struct MeaningHit: Hashable, Sendable {
    let conversationID: Conversation.ID
    let messageID: Message.ID
    /// How close, from -1 to 1: the cosine of the angle between the two vectors.
    let score: Float
}

/// What the messages of the chats mean, as the vectors an embedding model made of them, for finding the chats that
/// are about what was typed even when they share no word with it.
///
/// One vector stands for each message of a chat's thread on screen. A vector is brought to length one and kept as
/// one signed byte for each of its numbers, so that how alike two are is a sum of products and a thousand messages
/// take under a megabyte. None of a chat's words are kept: only vectors, identifiers and, for each message, a
/// number that says whether its words have changed since its vector was made.
struct MeaningIndex: Sendable, Equatable {
    /// The most of a message that is read, in characters, once its Markdown is taken out.
    static let textLimit = 2_000
    /// The fewest characters a message must have to be read: "Thanks!" means too little to be found by.
    static let minimumLength = 10
    /// How far above the rest a message must stand to count as found: this much over the mean of how alike every
    /// message looked at is to what was typed. Models differ in how alike they find any two texts, so a cut
    /// measured against the rest holds for all of them where one fixed number does not. This and the number after
    /// it were chosen by trial against a real server: what was meant stood 0.12 or more above the mean, and what
    /// only happened to be nearest stood under 0.11. A multiple of the scores' spread was tried and given up: a
    /// long chat on the subject widens the spread until nothing is found, and where nothing is alike the spread
    /// is so narrow that anything is.
    static let margin: Float = 0.12
    /// What a message must better as well, however far above the rest it stands.
    static let lowFloor: Float = 0.3
    /// The fewest messages a mean is worked out for: fewer may all be about what was typed.
    static let fewMessages = 20
    /// What a message must better where there are too few to measure it against.
    static let fewMessagesFloor: Float = 0.5
    /// The stamp of a chat whose reading was broken off: never a chat's own, so the chat is read again, when the
    /// vectors already made for it are kept.
    static let unfinishedStamp = Date.distantPast
    /// The most chats a search gives.
    static let resultLimit = 20
    private static let scale = MeaningVector.scale

    /// What was read of one chat.
    struct Chat: Sendable, Equatable {
        /// The chat's stamp when it was read; a chat stamped otherwise since is read again.
        let modifiedAt: Date
        /// The messages read, in the thread's order.
        let messageIDs: [Message.ID]
        /// What each message's words came to (`fingerprint`), so that a message unchanged is not sent again.
        let fingerprints: [UInt64]
        /// The messages' vectors one after another, each of the index's length.
        let vectors: [Int8]
    }

    /// The embedding model the vectors were made with, by the server's name for it.
    let model: String
    /// What the address of the chat server the vectors were made on comes to (`MeaningVector.server`): two servers
    /// may have another model under the same name. Never the address itself.
    let server: UInt64
    /// How many numbers a vector has; 0 until the first chat is read.
    private(set) var dimension: Int
    private(set) var chats: [Conversation.ID: Chat]

    /// An index with nothing read, for the given model on the given server.
    init(model: String, server: UInt64) {
        self.init(model: model, server: server, dimension: 0, chats: [:])
    }

    init(model: String, server: UInt64, dimension: Int, chats: [Conversation.ID: Chat]) {
        self.model = model
        self.server = server
        self.dimension = dimension
        self.chats = chats
    }

    /// Whether the vectors were made by the given model on the chat server at the given address.
    func isMadeBy(model: String, baseURL: URL) -> Bool {
        self.model == model && server == MeaningVector.server(at: baseURL)
    }

    /// How many messages have been read.
    var messageCount: Int {
        chats.values.reduce(0) { $0 + $1.messageIDs.count }
    }

    // MARK: Reading a message

    /// What is read of a message: its words without Markdown's marks on one line, cut to `textLimit`; `nil` for a
    /// message with too little in it.
    static func text(of message: Message) -> String? {
        let line = MarkdownPlainText.plain(ChatSearchIndex.searched(message.text)).collapsingWhitespace
        return line.count < minimumLength ? nil : String(line.prefix(textLimit))
    }

    /// Whether a message is likely to be read, told without reading it: for counting the messages still to read.
    static func isLikelyRead(_ message: Message) -> Bool {
        message.text.utf8.count >= minimumLength
    }

    /// A number that is the same for the same words on every launch (`MeaningVector.fingerprint`).
    static func fingerprint(_ text: String) -> UInt64 {
        MeaningVector.fingerprint(text)
    }

    /// A vector as it is kept (`MeaningVector.stored`); `nil` for one with no length or with something in it that
    /// is not a number.
    static func stored(_ vector: [Float]) -> [Int8]? {
        MeaningVector.stored(vector)
    }

    // MARK: Changing

    /// Takes in what was read of a chat, in place of whatever was kept of it. The first vectors taken in settle how
    /// long a vector is; a chat whose vectors are of another length is not taken in, and `false` is given. A chat
    /// with nothing in it to read is kept as read, and settles nothing.
    @discardableResult
    mutating func set(_ chat: Chat, for id: Conversation.ID, vectorLength: Int) -> Bool {
        guard chat.fingerprints.count == chat.messageIDs.count else {
            return false
        }
        if !chat.messageIDs.isEmpty {
            guard vectorLength > 0, chat.vectors.count == chat.messageIDs.count * vectorLength, dimension == 0 || dimension == vectorLength else {
                return false
            }
            dimension = vectorLength
        }
        chats[id] = chat
        return true
    }

    /// Lets go of every chat but those given, and says whether any went.
    mutating func keep(only ids: Set<Conversation.ID>) -> Bool {
        let count = chats.count
        chats = chats.filter { ids.contains($0.key) }
        return chats.count != count
    }

    /// Lets go of one chat, and says whether it was kept.
    mutating func remove(_ id: Conversation.ID) -> Bool {
        chats.removeValue(forKey: id) != nil
    }

    /// The vector kept for a message, if its words are still what they were when it was made.
    func vector(for messageID: Message.ID, fingerprint: UInt64, in id: Conversation.ID) -> [Int8]? {
        guard let chat = chats[id], let place = chat.messageIDs.firstIndex(of: messageID), chat.fingerprints[place] == fingerprint else {
            return nil
        }
        return Array(chat.vectors[place * dimension..<(place + 1) * dimension])
    }

    // MARK: Searching

    /// The message nearest in meaning to the given vector in each of the given chats, nearest first, leaving out
    /// those that do not stand out from the rest (`cut`). Nothing for a vector of another length than the index's.
    func nearest(to query: [Float], among ids: [Conversation.ID], limit: Int = MeaningIndex.resultLimit) -> [MeaningHit] {
        guard dimension > 0, query.count == dimension, let unit = MeaningVector.unit(query) else {
            return []
        }
        // Every chat read is scored, not only those asked about: the rest are what a hit is measured against, and
        // the few chats of one project, or those the words did not find, may all be about what was typed.
        let wanted = Set(ids)
        let found = chats.map { (id: $0.key, chat: $0.value) }.filter { !$0.chat.messageIDs.isEmpty }
        let mostRows = found.map(\.chat.messageIDs.count).max() ?? 0
        // Each chat's bytes are widened into the one buffer, and scored against the query in one multiplication.
        var rows = [Float](repeating: 0, count: mostRows * dimension)
        var scores = [Float](repeating: 0, count: mostRows)
        var hits: [MeaningHit] = []
        // Every score is counted, for the mean the cut is worked out from.
        var sum = 0.0
        for (id, chat) in found {
            let count = vDSP_Length(chat.messageIDs.count)
            vDSP_vflt8(chat.vectors, 1, &rows, 1, count * vDSP_Length(dimension))
            vDSP_mmul(rows, 1, unit, 1, &scores, 1, count, 1, vDSP_Length(dimension))
            var part: Float = 0
            vDSP_sve(scores, 1, &part, count)
            sum += Double(part / Self.scale)
            guard wanted.contains(id) else {
                continue
            }
            var best: Float = 0
            var place: vDSP_Length = 0
            vDSP_maxvi(scores, 1, &best, &place, count)
            hits.append(MeaningHit(conversationID: id, messageID: chat.messageIDs[Int(place)], score: best / Self.scale))
        }
        let cut = Self.cut(count: found.reduce(0) { $0 + $1.chat.messageIDs.count }, sum: sum)
        // Chats that score alike are listed by their identifiers, so that the order is the same each time.
        return Array(hits.filter { $0.score > cut }.sorted { first, second in
            first.score == second.score
                ? first.conversationID.rawValue.uuidString < second.conversationID.rawValue.uuidString
                : first.score > second.score
        }.prefix(limit))
    }

    /// What a message's score must better to count as found, given how many scores there were and what they add
    /// up to: `margin` above their mean and never less than `lowFloor`, or `fewMessagesFloor` alone where there
    /// are fewer than `fewMessages`.
    static func cut(count: Int, sum: Double) -> Float {
        count < fewMessages ? fewMessagesFloor : max(Float(sum / Double(count)) + margin, lowFloor)
    }
}
