import Foundation
import HearthCore
import os

/// Keeps the index of what the chats mean, and searches it: the chats are read into it a few messages at a time by
/// an embedding model on the user's own chat server, and what is typed is compared with what was read.
///
/// The index is kept in memory once it has been read from its file, and written back as it grows. Only chats that
/// are new or changed since they were read, by their stamp, are read again, and of those only the messages whose
/// words changed; chats that have gone are let go of, and private chats are never read. Neither a chat's words nor
/// what is searched for is logged or kept. The reading itself is in `MeaningSearchInteractor+Reading`.
public actor MeaningSearchInteractor {
    /// Where the vectors are made: the chat server, and the embedding model on it.
    public struct Target: Sendable, Equatable {
        public let baseURL: URL
        public let model: String

        public init(baseURL: URL, model: String) {
            self.baseURL = baseURL
            self.model = model
        }
    }

    /// How a reading of the chats ended.
    public enum PassEndKind: Sendable, Equatable {
        /// Every chat is read.
        case finished
        /// It was asked to wait, as while a reply is being written; there is more to read.
        case paused
        /// It gave up: the server did not answer, the index was cleared meanwhile, or the model is not one to use.
        case stopped
    }

    /// What a reading asks, and tells, as it goes.
    struct Hooks: Sendable {
        /// Whether the reading is to wait. While it says so nothing is sent, and the reading ends.
        let isPaused: @Sendable () async -> Bool
        /// Whether a chat is still there and not private, by the chats as they are now and not as they were
        /// when the reading began.
        let isWanted: @Sendable (Conversation.ID) async -> Bool
        /// Told how much has been read, as the reading begins and after each chat.
        let onProgress: @Sendable (MeaningIndexProgress) async -> Void
    }

    /// How many messages are sent to the server at once.
    static let batchSize = 16
    /// How many messages are read between one writing of the file and the next.
    static let saveInterval = 5_000
    /// How long a reading goes on with something read before the file is written, however little was read: a slow
    /// server, or an app ended out of sight, then loses a minute's reading at most.
    static let saveDelay: TimeInterval = 60
    /// The fewest characters that are searched for by meaning.
    static let minimumQueryLength = 2
    /// How many chats one after another the server may refuse before a reading gives up until the next: a server
    /// that refuses everything, as when the model has been removed from it, is not asked about every chat.
    static let failureLimit = 3
    /// How long the server is given to make the vector of what was typed. Short, since someone is waiting.
    public static let queryTimeout: Duration = .seconds(8)

    /// The model now makes vectors of another length than those kept.
    struct LengthChanged: Error {}

    let provider: MeaningSearchDataProvider
    let logger = Logger(for: MeaningSearchInteractor.self)
    /// What has been read; `nil` until the file has been looked for, and when there is nothing.
    var index: MeaningIndex?
    private var hasReadFile = false
    /// How many messages were read, and chats let go of, since the chats' file was last written.
    var unsavedCount = 0
    /// When the chats' file was last written, or the reading under way began if that was later.
    var savedAt = Date.distantPast
    /// How many passages were read, and files let go of, since the passages' file was last written.
    var unsavedPassageCount = 0
    /// When the passages' file was last written, or the reading under way began if that was later.
    var passagesSavedAt = Date.distantPast
    /// Counts the times the index was cleared or begun again for another model, so that a reading under way then
    /// adds nothing to the new one.
    private(set) var generation = 0
    private var isUpdating = false
    /// The chats the server refused, each with its stamp then: not asked about again until it changes. Kept only
    /// while the app runs, so that a server put right is asked again at the next launch.
    var tried: [Conversation.ID: Date] = [:]
    /// What has been read of the projects' reference files; `nil` until the file has been looked for, and when
    /// there is nothing. It is made, cleared and begun again with the chats' index (`+Documents`).
    var passages: PassageIndex?
    /// The reference files the server refused, each with what its text came to then. Kept only while the app runs.
    var triedDocuments: [AttachedDocument.ID: UInt64] = [:]
    var isReadingDocuments = false
    private let queryTimeout: Duration
    let now: @Sendable () -> Date

    /// - Parameters:
    ///   - queryTimeout: How long the server is given for what was typed. A test gives its own.
    ///   - now: The time, for writing the files as a reading goes on. A test gives its own.
    public init(
        provider: MeaningSearchDataProvider,
        queryTimeout: Duration = MeaningSearchInteractor.queryTimeout,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.provider = provider
        self.queryTimeout = queryTimeout
        self.now = now
    }

    // MARK: Reading the chats

    /// Reads into the index the chats that are new or changed since they were read, the most lately active first,
    /// and lets go of those that have gone or become private. It stops quietly when the server does not answer;
    /// what was read by then is kept, and the next reading goes on from there. A chat the server refuses is passed
    /// over, and the reading goes on with the next.
    ///
    /// - Parameters:
    ///   - isPaused: Asked before each chat and each request to the server; while it says so nothing is sent, and
    ///     the reading ends.
    ///   - isWanted: Asked before each chat and each request whether the chat is still there and not private.
    ///   - onProgress: Told how much has been read, as the reading begins and after each chat.
    @discardableResult
    public func update(
        with conversations: [Conversation],
        target: Target,
        isPaused: @escaping @Sendable () async -> Bool = { false },
        isWanted: @escaping @Sendable (Conversation.ID) async -> Bool = { _ in true },
        onProgress: @escaping @Sendable (MeaningIndexProgress) async -> Void = { _ in }
    ) async -> PassEndKind {
        guard EmbeddingModelRule.allows(target.model), !isUpdating else {
            return .stopped
        }
        isUpdating = true
        defer { isUpdating = false }
        let chats = conversations.filter { !$0.isPrivate }
        let hooks = Hooks(isPaused: isPaused, isWanted: isWanted, onProgress: onProgress)
        do {
            return try await pass(over: chats, target: target, hooks: hooks)
        } catch {
            // The vectors are of a new length: everything is read again, once.
            index = MeaningIndex(model: target.model, server: MeaningVector.server(at: target.baseURL))
            tried = [:]
            return (try? await pass(over: chats, target: target, hooks: hooks)) ?? .stopped
        }
    }

    /// Forgets everything read and removes the file. A reading under way adds nothing more.
    public func clear() async throws {
        generation += 1
        index = nil
        tried = [:]
        passages = nil
        triedDocuments = [:]
        unsavedCount = 0
        unsavedPassageCount = 0
        hasReadFile = true
        try await provider.delete()
    }

    /// Writes each file now if anything was read or let go of since it was last written, as when the app goes out
    /// of sight and may not come back. A reading under way goes on.
    public func saveUnsaved() async {
        if unsavedCount > 0 {
            await save(at: generation)
        }
        if unsavedPassageCount > 0 {
            await savePassages(at: generation)
        }
    }

    /// The indexes for the given model on the given server: what is kept, read from the files the first time, or
    /// empty ones where what is kept was made with another model or on another server. Returns the chats' index
    /// as it was kept before.
    @discardableResult
    func currentIndex(for target: Target) -> MeaningIndex? {
        readFiles()
        let before = index
        let server = MeaningVector.server(at: target.baseURL)
        if before?.isMadeBy(model: target.model, baseURL: target.baseURL) != true {
            // A reading under way was for the other model or server: what it has still to bring is not for this index.
            generation += 1
            tried = [:]
            unsavedCount = 0
            index = MeaningIndex(model: target.model, server: server)
        }
        if passages?.isMadeBy(model: target.model, baseURL: target.baseURL) != true {
            // The passages go with the chats: vectors of two models, or of two servers, cannot be compared.
            triedDocuments = [:]
            unsavedPassageCount = 0
            passages = PassageIndex(model: target.model, server: server)
        }
        return before
    }

    /// Reads both indexes from their files, the first time anything is asked of them. A file that is not an index
    /// is none, and is not asked for again.
    func readFiles() {
        guard !hasReadFile else {
            return
        }
        // Said first, so that whatever becomes of the files they are looked for once.
        hasReadFile = true
        index = provider.load().flatMap(MeaningIndex.init(fileData:))
        passages = provider.loadPassages().flatMap(PassageIndex.init(fileData:))
    }

    /// Whether enough was read, or enough time has gone by with something read, for the chats' file to be written.
    var isSaveDue: Bool {
        Self.isSaveDue(unsaved: unsavedCount, since: savedAt, now: now())
    }

    /// The rule for writing a file as a reading goes on: every `saveInterval` messages or passages, and after
    /// `saveDelay` with anything unwritten at all.
    static func isSaveDue(unsaved: Int, since savedAt: Date, now: Date) -> Bool {
        unsaved >= saveInterval || (unsaved > 0 && now.timeIntervalSince(savedAt) >= saveDelay)
    }

    /// Writes the file, unless the index was cleared since the reading began. A file that cannot be written is
    /// logged, and written with whatever is read next.
    func save(at generation: Int) async {
        guard generation == self.generation, let index else {
            return
        }
        unsavedCount = 0
        savedAt = now()
        do {
            try await provider.save(index.fileData)
        } catch {
            logger.error("The index for search by meaning could not be written: \(error.localizedDescription, privacy: .public)")
        }
        // Cleared while it was being written: the file goes again.
        if generation != self.generation {
            try? await provider.delete()
        }
    }

    // MARK: Searching

    /// The chats with a message that means something close to what was typed, closest first, each with that
    /// message. Nothing when the server does not answer in time, nothing has been read, or the search was cancelled.
    ///
    /// - Parameters:
    ///   - projectID: The project whose chats alone are wanted; `nil` for every chat.
    ///   - excluded: Chats not wanted, as those the search by words already found.
    public func related(
        to query: String,
        in conversations: [Conversation],
        projectID: Project.ID?,
        excluding excluded: Set<Conversation.ID>,
        target: Target
    ) async -> [ChatSearchResult] {
        let words = query.collapsingWhitespace
        guard words.count >= Self.minimumQueryLength, EmbeddingModelRule.allows(target.model), !Task.isCancelled else {
            return []
        }
        currentIndex(for: target)
        let chats = conversations.filter { !$0.isPrivate && !excluded.contains($0.id) && (projectID == nil || $0.projectID == projectID) }
        guard index?.messageCount ?? 0 > 0, !chats.isEmpty,
              let vector = await queryVector(for: String(words.prefix(MeaningIndex.textLimit)), target: target),
              !Task.isCancelled, let index, index.isMadeBy(model: target.model, baseURL: target.baseURL) else {
            return []
        }
        let found = Dictionary(chats.map { ($0.id, $0) }) { first, _ in first }
        return index.nearest(to: vector, among: chats.map(\.id)).compactMap { hit in
            // A message that has gone from the thread since it was read is not shown.
            guard let message = found[hit.conversationID]?.messages.first(where: { $0.id == hit.messageID }) else {
                return nil
            }
            let snippet = ChatSearchSnippet(of: ChatSearchIndex.searched(message.text), terms: [])
            return ChatSearchResult(conversationID: hit.conversationID, match: ChatSearchMatch(messageID: message.id, role: message.role, snippet: snippet))
        }
    }

    /// The vector the model makes of what was typed, told that it is a search where the model wants telling;
    /// `nil` when the server fails or takes longer than it is given, and its answer is then no longer waited for.
    func queryVector(for words: String, target: Target) async -> [Float]? {
        let text = EmbeddingModelRule.prefixes(for: target.model).query + words
        let timeout = queryTimeout
        return await withTaskGroup(of: [Float]?.self) { [embed = provider.embed] group in
            group.addTask { try? await embed(target.baseURL, target.model, [text]).first }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}
