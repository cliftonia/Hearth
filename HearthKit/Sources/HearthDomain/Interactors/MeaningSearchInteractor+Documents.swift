import Foundation
import HearthCore

// Reading the projects' reference files into the index of passages, and finding the passages nearest in meaning to
// a question. It is the reading of the chats over again: the same server and model, the same vectors, the same
// waiting while a reply is written, and the same counting of clearings, so that a reading under way when the
// index is cleared or begun again for another model adds nothing to the new one.
extension MeaningSearchInteractor {
    /// What a reading of the files asks, and tells, as it goes.
    struct DocumentHooks: Sendable {
        /// Whether the reading is to wait. While it says so nothing is sent, and the reading ends.
        let isPaused: @Sendable () async -> Bool
        /// The text of a file as it is kept now; `nil` for one that has gone.
        let text: @Sendable (AttachedDocument.ID) async -> String?
        /// Whether a file is still one to read, by the projects as they are now and not as they were when the
        /// reading began.
        var isWanted: @Sendable (AttachedDocument.ID) async -> Bool = { _ in true }
        /// Told how many of a file's passages have been read, as the reading begins and after each request.
        let onProgress: @Sendable (AttachedDocument.ID, MeaningIndexProgress) async -> Void
    }

    /// What stands for a passage with no words in it, which a server may refuse to make a vector of.
    static let blankPassage = "-"

    // MARK: Reading the files

    /// Reads into the index the passages of the given files that are not read yet, a file at a time and a few
    /// passages to a request, and lets go of every file not among them. A file whose text comes to what it did
    /// when it was read is not read again, and one broken off is taken up where it stopped.
    @discardableResult
    func updateDocuments(_ documents: [ProjectDocument], target: Target, hooks: DocumentHooks) async -> PassEndKind {
        guard EmbeddingModelRule.allows(target.model), !isReadingDocuments else {
            return .stopped
        }
        isReadingDocuments = true
        defer { isReadingDocuments = false }
        do {
            return try await documentPass(over: documents, target: target, hooks: hooks)
        } catch {
            // The vectors are of a new length: everything is read again, once.
            passages = PassageIndex(model: target.model, server: MeaningVector.server(at: target.baseURL))
            triedDocuments = [:]
            return (try? await documentPass(over: documents, target: target, hooks: hooks)) ?? .stopped
        }
    }

    /// Lets go of what was read of the given files, as when they are removed from a project or their project is
    /// deleted, and writes the file again without them.
    func forgetDocuments(_ ids: [AttachedDocument.ID]) async {
        readFiles()
        guard let kept = passages, !ids.isEmpty else {
            return
        }
        let wanted = Set(kept.files.keys).subtracting(ids)
        if passages?.keep(only: wanted) == true {
            await savePassages(at: generation)
        }
    }

    /// One reading of the files. Throws only when the vectors turn out to be of another length than those kept.
    private func documentPass(over documents: [ProjectDocument], target: Target, hooks: DocumentHooks) async throws -> PassEndKind {
        currentIndex(for: target)
        let generation = generation
        if passages?.keep(only: Set(documents.map(\.id))) == true {
            unsavedPassageCount += 1
        }
        passagesSavedAt = now()
        for document in documents {
            if let file = passages?.files[document.id], file.fingerprint == document.fingerprint {
                let read = passages?.readCount(of: document.id, fingerprint: document.fingerprint) ?? 0
                await hooks.onProgress(document.id, MeaningIndexProgress(read: read, total: file.passageCount))
            }
        }
        let pending = documents.filter { document in
            passages?.isWhole(document.id, fingerprint: document.fingerprint) != true && triedDocuments[document.id] != document.fingerprint
        }
        var end = PassEndKind.finished
        var failureCount = 0
        for document in pending {
            let reading = try await read(document, target: target, hooks: hooks, generation: generation)
            guard generation == self.generation else {
                return .stopped
            }
            if reading == .failed {
                triedDocuments[document.id] = document.fingerprint
            }
            failureCount = reading == .failed ? failureCount + 1 : 0
            if let ended = Self.passEnd(after: reading, failureCount: failureCount) {
                end = ended
                break
            }
        }
        if unsavedPassageCount > 0 {
            await savePassages(at: generation)
        }
        return end
    }

    /// Reads the passages of one file that are not read yet, from where the last reading of it stopped, and says
    /// how it ended. What is made is taken into the index request by request, so a reading broken off keeps
    /// everything made by then; and the index's file is written as it goes under the chats' rule (`isSaveDue`),
    /// asked after each request, since one long book is many minutes' reading.
    ///
    /// After each answer the file is asked about once more (`DocumentHooks.isWanted`): of one removed from its
    /// project while the server was asked nothing is kept, and nothing more of it is sent.
    private func read(
        _ document: ProjectDocument,
        target: Target,
        hooks: DocumentHooks,
        generation: Int
    ) async throws -> ReadEndKind {
        if let end = await interruption(hooks: hooks) {
            return end
        }
        // A file whose text is no longer what its project says of it is left for the reading after the next save.
        guard let text = await hooks.text(document.id), MeaningVector.fingerprint(text) == document.fingerprint else {
            return .gone
        }
        let parts = PassageFinder().passages(of: text).map { $0.collapsingWhitespace }
        var place = passages?.files[document.id]?.passageCount == parts.count
            ? passages?.readCount(of: document.id, fingerprint: document.fingerprint) ?? 0
            : 0
        var vectors = Array((passages?.files[document.id]?.vectors ?? []).prefix(place * (passages?.dimension ?? 0)))
        let prefix = EmbeddingModelRule.prefixes(for: target.model).document
        var isBegun = false
        repeat {
            if isBegun, let end = await interruption(hooks: hooks) {
                return end
            }
            isBegun = true
            let batch = parts[place..<min(place + Self.batchSize, parts.count)].map { prefix + ($0.isEmpty ? Self.blankPassage : $0) }
            do {
                let new = batch.isEmpty ? [] : try await provider.embed(target.baseURL, target.model, batch).map(Self.kept)
                let isWanted = await hooks.isWanted(document.id)
                guard generation == self.generation else {
                    return .stopped
                }
                guard isWanted else {
                    unsavedPassageCount += passages?.remove(document.id) == true ? 1 : 0
                    return .gone
                }
                vectors += try Self.joined(new, asked: batch.count, vectorLength: passages?.dimension ?? 0)
                let file = PassageIndex.File(fingerprint: document.fingerprint, passageCount: parts.count, vectors: vectors)
                guard passages?.set(file, for: document.id, vectorLength: new.first?.count ?? passages?.dimension ?? 0) == true else {
                    throw LengthChanged()
                }
            } catch let error as LengthChanged {
                throw error
            } catch {
                // Only what kind of failure it was is logged, never what was being read.
                logger.info("A file was not read for search by meaning: \(String(describing: type(of: error)), privacy: .public)")
                return error is CancellationError || error is URLError ? .stopped : .failed
            }
            place += batch.count
            unsavedPassageCount += batch.count
            if Self.isSaveDue(unsaved: unsavedPassageCount, since: passagesSavedAt, now: now()) {
                await savePassages(at: generation)
            }
            await hooks.onProgress(document.id, MeaningIndexProgress(read: place, total: parts.count))
        } while place < parts.count
        return .whole
    }

    /// The vectors the server made of one request's passages, one after another. Throws when there is not one for
    /// each passage asked about, or they are not all of one length: the first's, or the index's where none came.
    private static func joined(_ new: [[Int8]], asked: Int, vectorLength: Int) throws -> [Int8] {
        let length = new.first?.count ?? vectorLength
        guard new.count == asked, new.allSatisfy({ $0.count == length }) else {
            throw LengthChanged()
        }
        return new.flatMap { $0 }
    }

    /// A vector as it is kept; one the server made nothing usable of is kept as zeros, which is like nothing.
    private static func kept(_ vector: [Float]) -> [Int8] {
        MeaningVector.stored(vector) ?? [Int8](repeating: 0, count: vector.count)
    }

    /// Why the files are not to be read further, if there is a reason: the reading was cancelled, or is to wait.
    private func interruption(hooks: DocumentHooks) async -> ReadEndKind? {
        if Task.isCancelled {
            return .stopped
        }
        return await hooks.isPaused() ? .paused : nil
    }

    /// Writes the file of the passages' index, unless it was cleared since the reading began.
    func savePassages(at generation: Int) async {
        guard generation == self.generation, let passages else {
            return
        }
        unsavedPassageCount = 0
        passagesSavedAt = now()
        do {
            try await provider.savePassages(passages.fileData)
        } catch {
            logger.error("The index of passages could not be written: \(error.localizedDescription, privacy: .public)")
        }
        // Cleared while it was being written: the file goes again.
        if generation != self.generation {
            try? await provider.delete()
        }
    }

    // MARK: Finding passages

    /// The passages of the given files nearest in meaning to the question, nearest first, as many as the allowance
    /// of characters holds, with no file given more than its share (`PassageIndex.fit`).
    ///
    /// `nil` when they cannot be told: a file among them is not wholly read yet, the server does not make a vector
    /// of the question in time, or nothing in the files is near it. The caller then chooses by words instead.
    ///
    /// - Parameter loadText: The text of a file as it is kept now, from which the passages chosen are cut.
    public func nearestPassages(
        to question: String,
        in documents: [ProjectDocument],
        target: Target,
        allowance: Int,
        loadText: @Sendable (AttachedDocument.ID) async -> String?
    ) async -> [DocumentPassage]? {
        let words = question.collapsingWhitespace
        guard words.count >= Self.minimumQueryLength, EmbeddingModelRule.allows(target.model), !documents.isEmpty, !Task.isCancelled else {
            return nil
        }
        currentIndex(for: target)
        guard let read = passages, documents.allSatisfy({ read.isWhole($0.id, fingerprint: $0.fingerprint) }),
              let vector = await queryVector(for: String(words.prefix(MeaningIndex.textLimit)), target: target),
              !Task.isCancelled, let index = passages, index.isMadeBy(model: target.model, baseURL: target.baseURL) else {
            return nil
        }
        let hits = index.nearest(to: vector, among: documents.map(\.id))
        let hitFiles = Set(hits.map(\.documentID))
        var cut: [AttachedDocument.ID: [DocumentPassage]] = [:]
        for document in documents where hitFiles.contains(document.id) {
            // A file changed since it was read gives nothing: its places are no longer its passages.
            guard let text = await loadText(document.id), MeaningVector.fingerprint(text) == document.fingerprint else {
                continue
            }
            cut[document.id] = DocumentPassage.all(of: AttachedDocument(id: document.id, name: document.name, text: text))
        }
        let candidates = hits.compactMap { hit in
            cut[hit.documentID].flatMap { $0.indices.contains(hit.place) ? $0[hit.place] : nil }
        }
        let chosen = PassageIndex.fit(candidates, allowance: allowance)
        return chosen.isEmpty ? nil : chosen
    }
}
