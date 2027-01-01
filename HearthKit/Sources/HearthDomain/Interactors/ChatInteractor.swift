import Foundation

/// Runs one turn of a conversation: the model's streamed reply, with any web searches along the way.
public final class ChatInteractor: Sendable {
    /// Something that happened during a turn, reported in the order it happened.
    public enum Event: Sendable, Equatable {
        /// A web search has begun for this query.
        case searching(String)
        /// Every source found so far in this turn.
        case sources([SearchSource])
        /// A search could not be made; the turn carries on without it.
        case searchFailed
        /// What became of a change the model asked to make to its memory.
        case memory(MemoryOutcome)
        /// More of the model's reasoning.
        case thinking(String)
        /// More of the reply.
        case text(String)
        /// The passages of the project's reference files the reply cited, once it is written: reported only for
        /// a turn that was given numbered passages, and then even when it cited none.
        case documentSources([DocumentSource])
        /// The turn's figures, once the reply has finished: reported last, and only where the server gave any.
        case statistics(ReplyStatistics)
    }

    /// Everything one turn needs: the conversation so far, the model, and what the model is allowed to do.
    public struct Turn: Sendable {
        public let history: [Message]
        public let model: ChatModel
        public let settings: ServerSettings
        public let searchMode: SearchModeKind
        public let style: ReplyStyle
        /// What is remembered about the user, to be carried into this turn.
        public let memories: [Memory]
        /// Makes a change to what is remembered. `nil` when the model may not change it.
        public let remember: (@Sendable (MemoryRequest) async -> MemoryOutcome)?
        /// Whether the conversation is private; the model is then told that nothing here will be remembered.
        public let isPrivate: Bool
        /// The project the conversation belongs to, if any; its instructions and reference files go into the turn.
        public let project: Project?
        /// The role the conversation was given when a persona was chosen for it, if one was.
        public let persona: ChatPersona?
        /// Whether the conversation was brought in from another service's export.
        public let isImported: Bool

        public init(
            history: [Message],
            model: ChatModel,
            settings: ServerSettings,
            searchMode: SearchModeKind,
            style: ReplyStyle,
            memories: [Memory] = [],
            remember: (@Sendable (MemoryRequest) async -> MemoryOutcome)? = nil,
            isPrivate: Bool = false,
            project: Project? = nil,
            persona: ChatPersona? = nil,
            isImported: Bool = false
        ) {
            self.history = history
            self.model = model
            self.settings = settings
            self.searchMode = searchMode
            self.style = style
            self.memories = memories
            self.remember = remember
            self.isPrivate = isPrivate
            self.project = project
            self.persona = persona
            self.isImported = isImported
        }
    }

    // MARK: Limits

    /// How many results are kept from one search.
    private static let maximumSources = 5
    /// How many times in one turn the model may go back to the web before it must answer.
    private static let maximumSearchRounds = 3
    /// How many of a search's results have their pages read, and how much of each page is kept.
    private static let maximumPagesRead = 3
    private static let pageExcerptLength = 2500
    /// How many changes to its memory the model may make in one turn.
    private static let maximumMemoryWrites = 2
    /// How many times the model is called in one turn, whatever it keeps asking for.
    private static let maximumRequests = 7

    let chat: ChatDataProvider
    private let search: SearchDataProvider
    /// Where a project's reference files are read from, and found by meaning.
    let files: ProjectFilesProvider
    private let now: @Sendable () -> Date

    public init(
        chat: ChatDataProvider,
        search: SearchDataProvider,
        files: ProjectFilesProvider = ProjectFilesProvider(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.chat = chat
        self.search = search
        self.files = files
        self.now = now
    }

    /// Runs the turn, reporting each event as it happens. Dropping the stream cancels the turn.
    public func run(_ turn: Turn) -> AsyncThrowingStream<Event, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await self.stream(turn) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: ChatError.remapping(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Side requests

    /// A few words naming the conversation, written by the model.
    public func title(for userText: String, model: ChatModel, settings: ServerSettings) async throws -> String {
        let prompt = "Write a title of at most five words for a conversation that begins with the message below. "
            + "Reply with the title only, without quotes or a full stop.\n\n\(userText.prefix(600))"
        return Conversation.generatedTitle(from: try await answer(to: prompt, model: model, settings: settings))
    }

    /// Questions the user might ask next, written by the model. Empty when there is nothing to go on.
    public func followUps(history: [Message], model: ChatModel, settings: ServerSettings) async throws -> [String] {
        let transformer = FollowUpTransformer()
        guard settings.ollamaURL != nil || !model.isOnServer, let prompt = transformer.prompt(history: history) else {
            return []
        }
        return transformer.questions(from: try await answer(to: prompt, model: model, settings: settings))
    }

    /// The model's whole answer to one plain request, which every side request is: not streamed, offered no tools
    /// and asked for no thinking. A failure of the server is given its meaning.
    func answer(to prompt: String, model: ChatModel, settings: ServerSettings) async throws -> String {
        let baseURL = try settings.chatURL(for: model)
        let request = ChatRequest(model: model, messages: [PromptMessage(role: .user, text: prompt)], thinking: .off)
        do {
            return try await chat.complete(baseURL, request)
        } catch {
            throw ChatError.remapping(error)
        }
    }
}

// MARK: - Running a turn

private extension ChatInteractor {
    /// Streams the reply. Along the way the model may stop to ask for a web search or to change what it
    /// remembers; each request is carried out, its result handed back, and the model carries on until it
    /// answers or has used its allowance.
    func stream(_ turn: Turn, report send: (Event) -> Void) async throws {
        // A model that cannot be reached ends the turn before anything is read or searched for.
        let baseURL = try turn.settings.chatURL(for: turn.model)
        let searchURL = turn.settings.searchURL
        // The project's files are read, and passages of them found, before the prompt is built: building it is
        // not a thing that can wait for a server.
        let projectFiles = await projectFiles(for: turn)
        let builder = Self.promptBuilder(for: turn, files: projectFiles)
        // What is reported is noted on its way, so that the citations in the finished reply can be told.
        var replyText = ""
        func report(_ event: Event) {
            if case .text(let text) = event {
                replyText += text
            }
            send(event)
        }
        var sources: [SearchSource] = []
        if turn.searchMode == .always, let searchURL, let query = builder.searchQuery(history: turn.history) {
            sources = await found(for: SearchRequest(query: query), at: searchURL, excluding: [], report: report)
            report(.sources(sources))
        }
        let citations = Citations(files: projectFiles, firstNumber: sources.count + 1, style: turn.style)
        let exchange = Exchange(
            baseURL: baseURL,
            isAutomatic: turn.searchMode == .automatic && searchURL != nil && turn.model.canUseTools,
            canRemember: turn.remember != nil && turn.model.canUseTools && !Self.carriesOutsideText(turn),
            // Results found as the model asks are numbered on from the passages of files the turn began with.
            search: searchURL.map { url in
                SearchSetup(url: url, isReadingPages: turn.settings.isPageReadingEnabled, builder: builder, numbersTaken: citations.numbersTaken)
            }
        )
        let messages = builder.messages(
            history: turn.history,
            sources: sources,
            style: turn.style,
            now: now(),
            offersSearch: exchange.isAutomatic,
            offersMemory: exchange.canRemember && sources.isEmpty
        )
        var progress = Progress(messages: messages, sources: sources, startedAt: now())
        try await converse(turn, exchange: exchange, progress: &progress, report: report)
        try Task.checkCancellation()
        if let cited = citations.sources(citedIn: replyText) {
            send(.documentSources(cited))
        }
        try reportStatistics(of: progress, report: send)
    }

    /// Asks the model, and asks it again after each thing it stopped to have done, until it answers without
    /// asking for anything or has used its allowance of requests.
    func converse(_ turn: Turn, exchange: Exchange, progress: inout Progress, report: (Event) -> Void) async throws {
        var joiner = ReplyJoiner()
        for _ in 0..<Self.maximumRequests {
            joiner.modelResumes()
            let offersSearch = exchange.isAutomatic && progress.searchRounds < Self.maximumSearchRounds
            // Once anything from the web is in the turn, memory is closed: a web page must not be able to plant a memory.
            let offersMemory = exchange.canRemember && progress.sources.isEmpty && progress.memoryWrites < Self.maximumMemoryWrites
            let request = ChatRequest(
                model: turn.model,
                messages: progress.messages,
                thinking: turn.style == .chat ? turn.settings.thinkingLevel : .off,
                isWebSearchOffered: offersSearch,
                isMemoryOffered: offersMemory
            )
            let asked = try await reply(to: request, at: exchange.baseURL, joiner: &joiner, report: report)
            progress.count(asked)
            var hasActed = false
            if offersMemory, let remember = turn.remember, !asked.memoryChanges.isEmpty {
                await apply(asked.memoryChanges, using: remember, to: &progress, report: report)
                hasActed = true
            }
            if offersSearch, let setup = exchange.search, !asked.searches.isEmpty {
                await run(asked.searches, with: setup, progress: &progress, report: report)
                hasActed = true
            }
            guard hasActed else {
                break
            }
        }
    }

    /// Whether the turn puts anything in front of the model that the user did not type.
    ///
    /// Memory is written only from what the user types. A file, a photo (which may hold text) or a web search
    /// anywhere in the conversation stays in front of the model for the rest of it, so memory is allowed only
    /// while the conversation holds nothing but plain typed text and replies to it. A project's reference files
    /// are in front of the model in the same way, so a project that has any closes memory too; a project with
    /// instructions alone does not, since the user typed those. A chat brought in from another service's export
    /// holds replies written elsewhere, from whatever that service read, so it closes memory as well.
    static func carriesOutsideText(_ turn: Turn) -> Bool {
        carriesOutsideText(history: turn.history, project: turn.project, isImported: turn.isImported)
    }

    /// The same rule for a conversation that is not being answered, as when it is asked what it has to teach:
    /// whether its messages, or the project it belongs to, hold text that did not come from the user's own typing.
    public static func carriesOutsideText(history: [Message], project: Project?, isImported: Bool = false) -> Bool {
        isImported || history.contains { !$0.documents.isEmpty || !$0.sources.isEmpty || !$0.imagesJPEG.isEmpty }
            || project?.documents.isEmpty == false
    }

    /// The builder of the turn's prompts, carrying everything that stands before the conversation itself.
    ///
    /// - Parameter files: What the turn is given of its project's reference files.
    static func promptBuilder(for turn: Turn, files: ProjectFiles = .nothing) -> PromptBuilder {
        PromptBuilder(
            instructions: turn.settings.customInstructions,
            profile: turn.settings.profile,
            memories: turn.memories,
            isPrivate: turn.isPrivate,
            project: turn.project,
            projectFiles: files,
            persona: turn.persona
        )
    }

    /// Makes the memory changes the model asked for, within the turn's allowance, and tells it what became of each.
    func apply(
        _ changes: [MemoryRequest],
        using remember: @Sendable (MemoryRequest) async -> MemoryOutcome,
        to progress: inout Progress,
        report: (Event) -> Void
    ) async {
        for change in changes.prefix(Self.maximumMemoryWrites - progress.memoryWrites) {
            let outcome = await remember(change)
            progress.memoryWrites += 1
            report(.memory(outcome))
            progress.messages.append(PromptMessage(role: .assistant, text: "", memoryRequest: change))
            progress.messages.append(PromptMessage(role: .tool, text: outcome.resultText, memoryRequest: change))
        }
    }

    /// Runs the searches the model asked for and hands it the results, with the text of the leading pages.
    func run(_ searches: [SearchRequest], with setup: SearchSetup, progress: inout Progress, report: (Event) -> Void) async {
        progress.searchRounds += 1
        var fresh: [SearchSource] = []
        for search in searches {
            fresh += await found(for: search, at: setup.url, excluding: progress.sources + fresh, report: report)
        }
        let results = setup.builder.searchResultsText(
            fresh,
            numberedFrom: setup.numbersTaken + progress.sources.count + 1,
            pages: setup.isReadingPages ? await pageTexts(for: fresh) : [:],
            isLastSearch: progress.searchRounds >= Self.maximumSearchRounds
        )
        progress.messages.append(PromptMessage(role: .assistant, text: "", searchQueries: searches.map(\.query)))
        progress.messages.append(PromptMessage(role: .tool, text: results))
        progress.sources += fresh
        report(.sources(progress.sources))
    }

    /// Streams one reply from the model and returns what it asked for along the way, with the call's figures. The joiner keeps its words
    /// apart from what the model wrote before it last stopped.
    func reply(
        to request: ChatRequest,
        at baseURL: URL?,
        joiner: inout ReplyJoiner,
        report: (Event) -> Void
    ) async throws -> Asked {
        var asked = Asked()
        for try await delta in chat.streamChat(baseURL, request) {
            switch delta {
            case .thinking(let text):
                asked.firstWordAt = asked.firstWordAt ?? now()
                report(.thinking(text))
            case .text(let text):
                asked.firstWordAt = asked.firstWordAt ?? now()
                report(.text(joiner.join(text)))
            case .searchRequested(let search):
                asked.searches.append(search)
            case .memoryRequested(let change):
                asked.memoryChanges.append(change)
            case .statistics(let statistics):
                asked.statistics = asked.statistics.adding(statistics)
            }
        }
        return asked
    }

    /// Searches the web. A failed search is reported and the turn carries on without it: the reply matters more.
    func found(for request: SearchRequest, at searchURL: URL, excluding known: [SearchSource], report: (Event) -> Void) async -> [SearchSource] {
        report(.searching(request.query))
        do {
            let results = try await search.search(searchURL, request).filter { result in
                !known.contains { $0.url == result.url }
            }
            return Array(results.prefix(Self.maximumSources))
        } catch {
            report(.searchFailed)
            return []
        }
    }

    /// Reads the pages behind the leading results, all at once. A page that cannot be read is simply
    /// left out: the result's snippet still stands, and the reply matters more than any one page.
    func pageTexts(for sources: [SearchSource]) async -> [URL: String] {
        let fetchPage = search.fetchPage
        let excerptLength = Self.pageExcerptLength
        return await withTaskGroup(of: (URL, String?).self) { group in
            for source in sources.prefix(Self.maximumPagesRead) {
                group.addTask {
                    guard let html = try? await fetchPage(source.url) else {
                        return (source.url, nil)
                    }
                    let text = HTMLTextTransformer().text(from: html, maximumLength: excerptLength)
                    return (source.url, text.count > 200 ? text : nil)
                }
            }
            var pages: [URL: String] = [:]
            for await (url, text) in group {
                pages[url] = text
            }
            return pages
        }
    }
}
