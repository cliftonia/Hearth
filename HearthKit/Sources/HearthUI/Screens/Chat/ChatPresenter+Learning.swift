import Foundation
import HearthDomain

// Learning from the open chat, when the user asks from its menu: the model is asked once what the chat shows about
// how the user wants a kind of task done, and what it notes is remembered as a memory a model saved would be.
extension ChatPresenter {
    /// How a chat was learned from: how many notes were remembered, and what went wrong, if anything did.
    private struct Learned {
        var savedCount = 0
        var error: ErrorViewConfiguration?
    }

    /// Whether the open chat can be learned from: it has a reply, and it may use memory, which a private chat may
    /// not and no chat may while memory is switched off.
    ///
    /// A chat that holds a file, a photo or a web search, belongs to a project with reference files, or was
    /// imported from another service, cannot be learned from either. A reply in such a chat is not given the memory tools, so that text from outside cannot
    /// be remembered, and learning would hand the same text to a model that is asked what to remember.
    var canLearnFromChat: Bool {
        let conversation = viewModel.conversation
        let isOutside = ChatInteractor.carriesOutsideText(
            history: conversation.messages, project: chatProject, isImported: conversation.isImported
        )
        return settings.allowsMemory(in: conversation) && !isOutside
            && conversation.messages.contains { $0.role == .assistant && !$0.text.isEmpty }
    }

    /// Whether the open chat is being learned from, which is when it is not to be asked again.
    var isLearningFromChat: Bool {
        viewModel.learningChatIDs.contains(viewModel.conversation.id)
    }

    /// The line under the latest reply: what was just remembered, changed or forgotten, or, with nothing newer to
    /// say, that the open chat is being learned from. That it is being learned from is kept in one place, the
    /// chats being learned from, and is said in that chat only.
    var shownMemoryNotice: String? {
        viewModel.memoryNotice ?? (isLearningFromChat ? Strings.memoryLearning : nil)
    }

    /// Asks the chat's model what the open chat shows about how the user works, and remembers what it notes.
    ///
    /// One request at a time for each chat, and none while a reply is being written. Opening another chat does not
    /// give it up, but that it is under way, and what came of it, is only said in the chat it was asked in.
    func learnFromChatAction() async {
        let conversation = viewModel.conversation
        guard canLearnFromChat, !viewModel.isStreaming, learnTasks[conversation.id] == nil else {
            return
        }
        guard let model = viewModel.selectedModel.flatMap(sideRequestModel) else {
            showError(ErrorViewConfiguration(from: ChatError.noModelSelected))
            return
        }
        let task = Task {
            let learned = await self.learn(from: conversation, model: model)
            self.learnTasks[conversation.id] = nil
            self.viewModel.learningChatIDs.remove(conversation.id)
            if let learned {
                self.show(learned, in: conversation.id)
            }
        }
        learnTasks[conversation.id] = task
        viewModel.learningChatIDs.insert(conversation.id)
        // Whatever was last said under the reply makes way for the line that says the chat is being learned from.
        viewModel.memoryNotice = nil
        await task.value
    }

    /// Gives up whatever is being learned and waits for it to end, so that nothing is remembered after everything
    /// has been erased.
    func settleLearning() async {
        for id in Array(learnTasks.keys) {
            await cancelLearning(for: id)
        }
    }

    /// Gives up what is being learned from one chat and waits for it to end, so that nothing is remembered from a
    /// chat after it has been deleted. What is being learned from any other chat carries on.
    func cancelLearning(for id: Conversation.ID) async {
        let task = learnTasks[id]
        task?.cancel()
        await task?.value
    }

    /// Asks for the notes and remembers them. `nil` when the request was given up, or memory was switched off
    /// while it was on its way, in which case nothing is remembered and nothing said.
    private func learn(from conversation: Conversation, model: ChatModel) async -> Learned? {
        let store = dependencies.memoryStore
        do {
            let notes = try await dependencies.chat.lessons(from: conversation.messages, memories: store.memories, model: model, settings: settings)
            guard !Task.isCancelled, settings.isMemoryEnabled else {
                return nil
            }
            return await remember(notes)
        } catch {
            guard !Task.isCancelled else {
                return nil
            }
            logger.error("Learning from the chat failed: \(error.localizedDescription, privacy: .public)")
            // The banner's retry asks for the last reply again, which is not what failed.
            return Learned(error: ErrorViewConfiguration(from: error).withoutRetry)
        }
    }

    /// Remembers each note as a memory saved by a model, counting only those that were kept. It stops at the first
    /// that cannot be: memory is full, or the list could not be written.
    private func remember(_ notes: [String]) async -> Learned {
        var learned = Learned()
        for note in notes {
            switch await dependencies.memoryStore.apply(.save(note), isFromUser: false) {
            case .saved:
                learned.savedCount += 1
            case .refused(.full):
                learned.error = ErrorViewConfiguration(message: Strings.memoryFull, retryActionLabel: nil)
                return learned
            case .refused(.notStored):
                learned.error = ErrorViewConfiguration(message: Strings.memoryNotStored, retryActionLabel: nil)
                return learned
            case .refused(.alreadySaved), .refused(.empty), .refused(.notFound), .refused(.writtenByUser), .updated, .deleted:
                continue
            }
        }
        return learned
    }

    /// Says what came of learning, under the latest reply of the chat it was asked in: how many notes were
    /// remembered, or that there was nothing new, and above the composer whatever went wrong. Nothing is said
    /// once another chat is open.
    private func show(_ learned: Learned, in id: Conversation.ID) {
        guard viewModel.conversation.id == id else {
            return
        }
        if learned.savedCount > 0 {
            viewModel.memoryNotice = Strings.memoryLearned(number: learned.savedCount)
        } else if learned.error == nil {
            viewModel.memoryNotice = Strings.memoryNothingLearned
        }
        if let error = learned.error {
            showError(error)
        } else if let notice = viewModel.memoryNotice {
            dependencies.announce(notice)
        }
    }
}
