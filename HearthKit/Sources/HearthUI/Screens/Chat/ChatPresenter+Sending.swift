import Foundation
import HearthCore
import HearthDomain
import os

// Sending a message, stopping a reply, and asking for a reply again.
extension ChatPresenter {
    /// Sends what is in the composer. If a sent message was being edited, it and everything after it are set aside
    /// as another version, and this takes their place.
    func sendAction() async {
        // Dictation ends before the draft is read: its last words would otherwise be written back into the composer
        // after it had been cleared.
        await stopDictation()
        guard viewModel.canSend, !viewModel.isStreaming else {
            return
        }
        // Checked before anything is cleared, so that what was written is still there once a model can be chosen.
        guard viewModel.isPictureMode || viewModel.selectedModel != nil else {
            showNoModelError()
            return
        }
        if !viewModel.isPictureMode, let model = viewModel.selectedModel, asksConsent(for: model, before: { [weak self] in await self?.sendAction() }) {
            return
        }
        let text = viewModel.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        // An edited message that was the checkpoint hands its summary on: what came before it has not changed.
        let summary = viewModel.conversation.messages.first { $0.id == viewModel.editingMessageID }?.contextSummary
        let message = Message(role: .user, text: text, imagesJPEG: viewModel.pendingImagesJPEG, documents: viewModel.pendingDocuments)
            .summarising(summary)
        setAsideEditedMessages()
        viewModel.draft = ""
        viewModel.pendingImagesJPEG = []
        viewModel.pendingDocuments = []
        if viewModel.isPictureMode {
            await submitPicture(message)
        } else if isResearchChosen, !text.isEmpty {
            await submitResearch(message)
        } else {
            await submit(message)
        }
    }

    /// Sends words that were not written in the composer, as a voice conversation does, with any pictures taken
    /// as they were spoken. `onDelta` receives each piece of reply text as it arrives.
    func submit(text: String, imagesJPEG: [Data] = [], style: ReplyStyle, onDelta: @escaping @MainActor (String) -> Void) async {
        await submit(Message(role: .user, text: text, imagesJPEG: imagesJPEG), style: style, onDelta: onDelta)
    }

    /// Adds the user's message and streams the reply. A reply still on its way, as when words are spoken while one
    /// is being written, is stopped first and what arrived of it kept.
    func submit(_ message: Message, style: ReplyStyle = .chat, onDelta: (@MainActor (String) -> Void)? = nil) async {
        guard let model = viewModel.selectedModel else {
            showNoModelError()
            return
        }
        await stopAction()
        await stopDictation()
        let conversation = viewModel.conversation
        let isFirstMessage = conversation.messages.isEmpty
        let text = message.text.isEmpty ? (message.documents.first?.name ?? "") : message.text
        viewModel.conversation = conversation.updating(
            title: isFirstMessage ? Conversation.provisionalTitle(from: text) : nil,
            modelID: model.id,
            messages: conversation.messages + [message]
        )
        await reply(model: model, style: style, onDelta: onDelta)
        if isFirstMessage, style == .voice {
            // A spoken reply is only finished being said once this returns, so the name is not waited for.
            namingTask = Task { await nameConversation(conversation.id, from: text, model: model) }
        } else if isFirstMessage {
            await nameConversation(conversation.id, from: text, model: model)
        }
        if style == .chat {
            summariseIfLong(model: model)
            await suggestFollowUps(model: model)
        }
    }

    /// Says why there is no model to send to: none is chosen, or the server was reached and has none.
    func showNoModelError() {
        showError(noModelsError ?? ErrorViewConfiguration(from: ChatError.noModelSelected))
    }

    /// What to say when the server was reached and has no models, and no provider has any either; `nil` otherwise.
    var noModelsError: ErrorViewConfiguration? {
        let isServerEmpty = models.isEmpty && dependencies.modelStore.reachability == .reachable
        return isServerEmpty ? ErrorViewConfiguration(message: Strings.errorNoModelsOnServer) : nil
    }

    /// Stops a reply on its way, and with it any reading of that reply aloud.
    func stopAction() async {
        guard turnTask != nil else {
            return
        }
        turnTask?.cancel()
        await turnTask?.value
        turnTask = nil
        await stopSpeaking()
    }

    /// Makes a chat that has not yet begun private, or ordinary again. A private chat neither uses nor adds to memory.
    func togglePrivateAction() {
        guard viewModel.conversation.messages.isEmpty else {
            return
        }
        viewModel.conversation = viewModel.conversation.updating(isPrivate: !viewModel.conversation.isPrivate)
    }

    /// Repeats what failed: fetching the models if that is what failed or there are none, otherwise the last reply.
    func retryAction() async {
        viewModel.error = nil
        guard !models.isEmpty, !isModelRefreshOwed else {
            await refreshModelsAction()
            return
        }
        await regenerateAction()
    }

    /// Goes on with asking again, once the user has agreed to where the model is.
    private func askAgainAction(_ other: ChatModel?) async {
        if let other {
            await askAnotherModelAction(other)
        } else {
            await regenerateAction()
        }
    }

    /// Asks for another reply to the same message. The last reply is kept behind the new one as an earlier version.
    ///
    /// - Parameter other: A model to ask in place of the chat's own, which stays chosen (`askAnotherModelAction`).
    func regenerateAction(with other: ChatModel? = nil) async {
        guard !viewModel.isStreaming, let model = other ?? viewModel.selectedModel else {
            return
        }
        var messages = viewModel.conversation.messages
        var previous: Message?
        if messages.last?.role == .assistant {
            previous = messages.removeLast()
        }
        guard let asked = messages.last, asked.role == .user else {
            return
        }
        // A picture is asked for again from the picture server, not from the chat model.
        if previous?.isPicture == true || (previous == nil && viewModel.isPictureMode) {
            let id = viewModel.conversation.id
            viewModel.conversation = viewModel.conversation.updating(messages: Array(messages.dropLast()))
            await submitPicture(asked, replacing: previous)
            await restore(previous, in: id)
            return
        }
        if asksConsent(for: model, before: { [weak self] in await self?.askAgainAction(other) }) {
            return
        }
        viewModel.conversation = viewModel.conversation.updating(messages: messages)
        // A report is researched again, not answered from what the model already knows.
        if previous?.isResearch == true || (previous == nil && isResearchChosen) {
            await research(model: model, replacing: previous)
            return
        }
        await reply(model: model, style: .chat, replacing: previous, onDelta: nil)
        // What follows a reply is asked of the chat's own model, whichever model wrote this attempt.
        let own = viewModel.selectedModel ?? model
        summariseIfLong(model: own)
        await suggestFollowUps(model: own)
    }
}
