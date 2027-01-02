import Foundation
import HearthDomain

// Suggested follow-up questions, and the composer's switches for reading aloud, thinking and search.
extension ChatPresenter {
    var isAutoReadEnabled: Bool { settings.isAutoReadEnabled }
    /// How hard models are asked to think in the open chat: as its persona prefers, or else as saved.
    var thinkingLevel: ThinkingLevelKind { viewModel.chatThinkingLevel ?? settings.thinkingLevel }
    /// The settings a reply in the open chat is asked for with, which carry the chat's own thinking level.
    var turnSettings: ServerSettings { settings.updating(thinkingLevel: thinkingLevel) }

    /// The search toggle is only needed for models that cannot ask for a search themselves.
    var isSearchToggleVisible: Bool {
        isSearchAvailable && viewModel.selectedModel?.canUseTools == false
    }

    /// A model that can call tools searches when it judges it should; any other searches when the toggle is on.
    func searchMode(for model: ChatModel) -> SearchModeKind {
        guard isSearchAvailable else {
            return .off
        }
        if model.canUseTools {
            return .automatic
        }
        return viewModel.isSearchEnabled ? .always : .off
    }

    /// Lets a model change what is remembered; the change is made here, on the store the settings also show.
    var rememberClosure: @Sendable (MemoryRequest) async -> MemoryOutcome {
        let store = dependencies.memoryStore
        return { request in
            await store.apply(request, isFromUser: false)
        }
    }

    /// The line shown to the user when something is remembered, changed or forgotten. Refusals are not shown.
    static func notice(for outcome: MemoryOutcome) -> String? {
        switch outcome {
        case .saved(let memory):
            Strings.memorySaved(memory.text)
        case .updated(let memory):
            Strings.memoryUpdated(memory.text)
        case .deleted(let memory):
            Strings.memoryForgotten(memory.text)
        case .refused:
            nil
        }
    }

    /// Remembers how hard models should think, for this reply and those that follow.
    func selectThinkingLevelAction(_ level: ThinkingLevelKind) {
        viewModel.chatThinkingLevel = nil
        do {
            try dependencies.settingsStore.update(settings.updating(thinkingLevel: level))
        } catch {
            logger.error("Saving the thinking level failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Turns reading every reply aloud on or off. Turning it off also silences a reply being read.
    func toggleAutoReadAction() async {
        let isEnabled = !settings.isAutoReadEnabled
        do {
            try dependencies.settingsStore.update(settings.updating(isAutoReadEnabled: isEnabled))
        } catch {
            logger.error("Saving the read-aloud switch failed: \(error.localizedDescription, privacy: .public)")
        }
        if !isEnabled {
            await stopSpeaking()
        }
    }

    /// Sends a suggested question as the user's next message.
    func followUpAction(_ question: String) async {
        guard !viewModel.isStreaming else {
            return
        }
        if let model = viewModel.selectedModel, asksConsent(for: model, before: { [weak self] in await self?.followUpAction(question) }) {
            return
        }
        // While research is chosen for the chat, a suggested question is researched like a typed one.
        if isResearchChosen {
            await submitResearch(Message(role: .user, text: question))
        } else {
            await submit(Message(role: .user, text: question))
        }
    }

    /// Asks the model what the user might ask next. Suggestions are a nicety: without them the chat is complete.
    func suggestFollowUps(model: ChatModel) async {
        guard settings.isFollowUpsEnabled, let reply = viewModel.conversation.messages.last, reply.role == .assistant,
              let model = sideRequestModel(for: model) else {
            return
        }
        let conversationID = viewModel.conversation.id
        let questions = (try? await dependencies.chat.followUps(history: viewModel.conversation.messages, model: model, settings: settings)) ?? []
        // The user may have moved on while the model was thinking of questions.
        let isCurrent = viewModel.conversation.id == conversationID && viewModel.conversation.messages.last?.id == reply.id
        if isCurrent, !viewModel.isStreaming {
            viewModel.followUps = questions
        }
    }
}
