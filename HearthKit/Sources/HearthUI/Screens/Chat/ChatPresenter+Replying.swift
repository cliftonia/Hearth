import Foundation
import HearthDomain

// Streaming a reply into the conversation, saving it, and what follows from a finished turn.
extension ChatPresenter {
    /// Adds an empty reply to the conversation and fills it as the model answers. Returns once the turn is over,
    /// whether it finished, failed or was stopped, with what arrived saved.
    ///
    /// - Parameter replacing: The reply this one is another attempt at, whose versions it keeps behind it.
    func reply(model: ChatModel, style: ReplyStyle, replacing previous: Message? = nil, onDelta: (@MainActor (String) -> Void)?) async {
        let reply = previous?.startingNewVersion(writtenBy: model.id) ?? Message(role: .assistant, text: "", modelID: model.id)
        let usesMemory = settings.allowsMemory(in: viewModel.conversation)
        let turn = ChatInteractor.Turn(
            history: viewModel.conversation.messages,
            model: model,
            settings: turnSettings,
            searchMode: searchMode(for: model),
            style: style,
            memories: usesMemory ? dependencies.memoryStore.memories : [],
            remember: usesMemory ? rememberClosure : nil,
            isPrivate: viewModel.conversation.isPrivate,
            project: chatProject,
            persona: viewModel.conversation.persona,
            isImported: viewModel.conversation.isImported
        )
        viewModel.conversation = viewModel.conversation.updating(messages: viewModel.conversation.messages + [reply], updatedAt: dependencies.now())
        beginTurn()
        let events = dependencies.chat.run(turn)
        // A reply should outlive a glance at another app, for as long as iOS allows.
        backgroundActivity.begin(named: "Reply")
        await stopSpeaking()
        let narration = style == .chat ? beginNarration(of: reply.id) : nil
        // A voice conversation speaks its reply, which VoiceOver would talk over.
        await runTurn(replyID: reply.id, announcesFinish: style != .voice) {
            await self.consume(events, replyID: reply.id) { delta in
                onDelta?(delta)
                narration?.append(delta)
            }
            narration?.finish()
        } settle: {
            self.viewModel.searchingQuery = nil
        }
    }

    /// Clears what the last turn left on screen, and marks a new one as under way.
    func beginTurn() {
        viewModel.error = nil
        viewModel.followUps = []
        viewModel.memoryNotice = nil
        viewModel.isStreaming = true
    }

    /// Does a turn's work as the task that Stop cancels, then saves what arrived and lets the user know it is done.
    /// Called once the reply is in the conversation and the background allowance has begun, which this ends.
    ///
    /// - Parameters:
    ///   - announcesFinish: Whether VoiceOver is told when the reply has finished.
    ///   - work: Fills the reply; it returns once the turn has finished, failed or been stopped.
    ///   - settle: Clears the turn's own passing state, once streaming has ended and before the reply is saved.
    func runTurn(
        replyID: Message.ID,
        announcesFinish: Bool = true,
        work: @escaping @MainActor () async -> Void,
        settle: @escaping @MainActor () -> Void
    ) async {
        let task = Task {
            await work()
            self.viewModel.isStreaming = false
            settle()
            await self.save(self.discardingEmptyReply(replyID))
        }
        turnTask = task
        await task.value
        onTurnEnded?()
        await notifyReplyFinished(replyID)
        if announcesFinish {
            announceReplyFinished(replyID)
        }
        // A turn stopped to make way for another has that one's allowance to leave alone.
        if turnTask == task || turnTask == nil {
            backgroundActivity.end()
        }
    }

    /// Applies each event of the turn to the reply, and turns a failure into an error the user can read.
    func consume(_ events: AsyncThrowingStream<ChatInteractor.Event, any Error>, replyID: Message.ID, onDelta: (@MainActor (String) -> Void)?) async {
        let startedAt = dependencies.now()
        do {
            for try await event in events {
                apply(event, to: replyID, startedAt: startedAt)
                if case .text(let delta) = event {
                    onDelta?(delta)
                }
            }
        } catch is CancellationError {
            // Stopped by the user; what has arrived so far is kept.
        } catch {
            logger.error("Reply failed: \(error.localizedDescription, privacy: .public)")
            // A connection lost while the app was off screen is iOS suspending it, not the server or the VPN.
            showError(backgroundActivity.wasBackgrounded
                ? ErrorViewConfiguration(title: Strings.interruptedTitle, message: Strings.interruptedMessage)
                : ErrorViewConfiguration(from: error))
        }
    }

    /// Folds one event into the reply or into the view model's passing state.
    func apply(_ event: ChatInteractor.Event, to replyID: Message.ID, startedAt: Date) {
        guard let message = viewModel.conversation.messages.first(where: { $0.id == replyID }) else {
            return
        }
        let updated: Message
        switch event {
        case .searching(let query):
            viewModel.searchingQuery = query
            return
        case .sources(let sources):
            viewModel.searchingQuery = nil
            updated = message.updating(sources: sources)
        case .memory(let outcome):
            viewModel.memoryNotice = Self.notice(for: outcome) ?? viewModel.memoryNotice
            return
        case .searchFailed:
            viewModel.searchingQuery = nil
            showError(ErrorViewConfiguration(title: Strings.searchLabel, message: Strings.searchFailed, retryActionLabel: nil))
            return
        case .thinking(let delta):
            updated = message.updating(thinking: message.thinking + delta)
        case .text(let delta):
            let isFirstText = message.text.isEmpty && !message.thinking.isEmpty
            updated = message.updating(
                text: message.text + delta,
                thinkingSeconds: isFirstText ? Int(dependencies.now().timeIntervalSince(startedAt).rounded()) : nil
            )
        case .documentSources(let sources):
            updated = message.citing(sources)
        case .statistics(let statistics):
            updated = message.keeping(statistics)
        }
        viewModel.conversation = viewModel.conversation.replacing(updated)
    }

    /// A reply that never produced anything is removed rather than left as an empty row. If it was another attempt
    /// at an earlier reply, that earlier reply is shown again.
    func discardingEmptyReply(_ replyID: Message.ID) -> Conversation {
        let conversation = viewModel.conversation
        guard let reply = conversation.messages.first(where: { $0.id == replyID }), reply.text.isEmpty, reply.thinking.isEmpty else {
            return conversation
        }
        if let earlier = reply.droppingShownVersion() {
            let restored = conversation.replacing(earlier)
            viewModel.conversation = restored
            return restored
        }
        let trimmed = conversation.updating(messages: conversation.messages.filter { $0.id != replyID })
        viewModel.conversation = trimmed
        return trimmed
    }

    /// Writes the conversation to disk, telling the user if it could not be.
    func save(_ conversation: Conversation) async {
        do {
            try await dependencies.conversationStore.save(conversation)
        } catch {
            logger.error("Saving the conversation failed: \(error.localizedDescription, privacy: .public)")
            showError(ErrorViewConfiguration(message: Strings.errorSaveFailed, retryActionLabel: nil))
        }
    }

    /// Asks the model for a short title. The first words of the message stay as the title if it cannot.
    func nameConversation(_ id: Conversation.ID, from text: String, model: ChatModel) async {
        guard let model = sideRequestModel(for: model),
              let title = try? await dependencies.chat.title(for: text, model: model, settings: settings), !title.isEmpty,
              let stored = dependencies.conversationStore.conversation(for: id) else {
            return
        }
        if viewModel.conversation.id == id {
            viewModel.conversation = viewModel.conversation.updating(title: title)
        }
        await save(stored.updating(title: title))
    }

    /// Gives up a name still being asked for, and waits out one being written, so that nothing is saved to a chat
    /// after it has been deleted or everything has been erased. Summaries on their way are given up with it. What
    /// is being learned from a chat is given up apart: for the one chat that is deleted (`cancelLearning(for:)`),
    /// or for all of them when everything is erased (`settleLearning`).
    func settleNaming() async {
        namingTask?.cancel()
        await namingTask?.value
        namingTask = nil
        await settleSummaries()
    }

    /// The model a short request beside a chat is sent to: the chat's own, unless that is a cloud provider's and
    /// there is a chat server, which then answers instead. `nil` when the request is not to be made.
    func sideRequestModel(for model: ChatModel) -> ChatModel? {
        SideRequestRule.model(
            for: model,
            isServerConfigured: settings.ollamaURL != nil,
            serverModels: dependencies.modelStore.serverModels,
            defaultID: settings.defaultModelID
        )
    }

    /// Keeps the chosen model if it is still listed; otherwise settles on the one `ModelFallbackRule` allows: the
    /// chat's own, or for a chat without one the default, and in place of either that is gone only a model on the
    /// user's own server. With none it may use, no model is chosen, and sending says so.
    func selectAvailableModel() {
        if let selected = viewModel.selectedModel, models.contains(selected) {
            return
        }
        viewModel.selectedModel = fallbackModel(for: viewModel.conversation)
    }

    /// The model `ModelFallbackRule` gives for the chat, by the model it was last held with and whether anything
    /// has been said in it, from the models now listed.
    func fallbackModel(for conversation: Conversation) -> ChatModel? {
        let store = dependencies.modelStore
        return ModelFallbackRule.model(
            chatID: conversation.modelID,
            defaultID: settings.defaultModelID,
            current: viewModel.selectedModel,
            hasMessages: !conversation.messages.isEmpty,
            offer: ModelFallbackRule.Offer(
                serverModels: store.serverModels,
                cloudModels: store.cloud.models,
                isServerConfigured: settings.ollamaURL != nil
            )
        )
    }
}
