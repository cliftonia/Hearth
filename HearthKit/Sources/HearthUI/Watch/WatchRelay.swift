import Foundation
import HearthDomain
import HearthWatchLink
import os

/// Answers the watch: turns what the wearer said into words, puts them to the chat, and sends the reply back a
/// sentence at a time to be spoken on the wrist.
///
/// The watch has neither a speech recogniser nor a way to the user's servers, so the phone lends it both. It has no
/// screen of its own: the conversation is the one the chat screen shows.
@MainActor
final class WatchRelay {
    /// What the relay asks of the chat, reached through closures.
    struct Chat {
        /// Reads the saved conversations if nothing has yet, as when the watch woke the app.
        let loadSaved: @MainActor () async -> Void
        /// Asks the server for its models if nothing has yet, which can take as long as the server takes to answer.
        let loadModels: @MainActor () async -> Void
        let status: @MainActor () -> WatchStatus
        let newChat: @MainActor () async -> Void
        /// Opens a saved conversation; `false` if it is no longer there.
        let openChat: @MainActor (String) async -> Bool
        /// Chooses a model by the name it was listed by and, from a watch that knows it, its identifier.
        let chooseModel: @MainActor (_ name: String, _ id: String?) -> Void
        /// Sends the words to the chat; the closure receives the reply piece by piece.
        let runTurn: @MainActor (String, @escaping @MainActor (String) -> Void) async -> Void
        /// Stops a reply that is still on its way.
        let stopTurn: @MainActor () async -> Void
        /// A sentence spoken in the voice chosen on the phone; `nil` if there is no speech server or it failed, and
        /// the watch is to speak the sentence itself.
        let voice: @MainActor (String) async -> Data?
    }

    struct Dependencies {
        let link: WatchLinkProvider
        let transcription: RecordingTranscriptionProvider
        let chat: Chat
        /// Asks the system for time to finish while the app is in the background; the closure it returns gives the
        /// time back.
        let holdBackgroundTime: @MainActor () -> @MainActor () -> Void
    }

    private let dependencies: Dependencies
    private let logger = Logger(for: WatchRelay.self)
    private var listening: Task<Void, Never>?
    /// The turn being answered, kept so that the next one, or a request to stop, can cut it short.
    private var turnTask: Task<Void, Never>?
    /// The conversation the watch last asked for was gone.
    private var isSessionMissing = false

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    /// Opens the line and answers the watch for as long as the app runs.
    func start() {
        guard listening == nil else {
            return
        }
        dependencies.link.start()
        listening = Task { [weak self, requests = dependencies.link.requests()] in
            for await request in requests {
                await self?.handle(request)
            }
        }
    }

    func handle(_ request: WatchRequest) async {
        switch request {
        case .status:
            // The conversations are on the phone and go at once; the models follow when the server has answered.
            await dependencies.chat.loadSaved()
            sendStatus()
            await dependencies.chat.loadModels()
            sendStatus()
        case .startSession:
            await cutTurnShort()
            await prepare()
            await dependencies.chat.newChat()
            isSessionMissing = false
        case .resumeSession(let id):
            await cutTurnShort()
            await prepare()
            isSessionMissing = !(await dependencies.chat.openChat(id))
        case .say(let turnID, let audio):
            await cutTurnShort()
            turnTask = Task { await self.answer(turnID: turnID, audio: audio) }
        case .stop:
            await cutTurnShort()
        case .chooseModel(let name, let id):
            dependencies.chat.chooseModel(name, id)
            sendStatus()
        }
    }

    /// Waits for the turn being answered, as a test does.
    func waitForTurn() async {
        await turnTask?.value
    }
}

private extension WatchRelay {
    func prepare() async {
        await dependencies.chat.loadSaved()
        await dependencies.chat.loadModels()
    }

    func sendStatus() {
        dependencies.link.send(.status(dependencies.chat.status()))
    }

    func cutTurnShort() async {
        guard let turnTask else {
            return
        }
        turnTask.cancel()
        await dependencies.chat.stopTurn()
        await turnTask.value
        self.turnTask = nil
    }

    func answer(turnID: UUID, audio: Data) async {
        let giveBackTime = dependencies.holdBackgroundTime()
        defer { giveBackTime() }
        let send = dependencies.link.send
        guard !isSessionMissing else {
            send(.failed(turnID: turnID, kind: .sessionMissing))
            return
        }
        let words: String
        do {
            words = try await dependencies.transcription.transcribe(audio).trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            logger.error("The watch's recording could not be turned into words: \(error.localizedDescription, privacy: .public)")
            send(.failed(turnID: turnID, kind: .cannotListen))
            return
        }
        guard !Task.isCancelled else {
            return
        }
        guard !words.isEmpty else {
            send(.failed(turnID: turnID, kind: .nothingHeard))
            return
        }
        send(.heard(turnID: turnID, text: words))
        let reply = WatchReply()
        // Sentences are voiced one after another, in order, while the rest of the reply is still being written.
        let (sentences, feed) = AsyncStream.makeStream(of: String.self)
        let speaking = Task { await self.deliver(sentences, turnID: turnID) }
        await dependencies.chat.runTurn(words) { delta in
            reply.append(delta).forEach { feed.yield($0) }
        }
        reply.finish().forEach { feed.yield($0) }
        feed.finish()
        await withTaskCancellationHandler {
            await speaking.value
        } onCancel: {
            speaking.cancel()
        }
        guard !Task.isCancelled else {
            return
        }
        send(reply.hasSentences ? .finished(turnID: turnID) : .failed(turnID: turnID, kind: .cannotAnswer))
        // The conversation now has a title and a time of its own, which the watch's list should show.
        sendStatus()
    }
}

private extension WatchRelay {
    /// Sends each sentence to the watch: as sound in the phone's voice where that can be had, as words otherwise.
    func deliver(_ sentences: AsyncStream<String>, turnID: UUID) async {
        let send = dependencies.link.send
        for await sentence in sentences {
            let audio = await dependencies.chat.voice(sentence)
            guard !Task.isCancelled else {
                return
            }
            if let audio, !audio.isEmpty {
                WatchLinkCodec.clips(turnID: turnID, text: sentence, audio: audio).forEach(send)
            } else {
                send(.sentence(turnID: turnID, text: sentence))
            }
        }
    }
}

/// Cuts a reply into sentences as it is written.
@MainActor
private final class WatchReply {
    private var chunker = SentenceChunker()
    private(set) var hasSentences = false

    func append(_ delta: String) -> [String] {
        note(chunker.append(delta))
    }

    func finish() -> [String] {
        note(chunker.finish())
    }

    private func note(_ sentences: [String]) -> [String] {
        hasSentences = hasSentences || !sentences.isEmpty
        return sentences
    }
}
