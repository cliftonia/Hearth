import Foundation
import HearthDomain

// The persona of a chat: the role it is given before its first message, as the plus menu and the row beneath a Mac's
// composer choose it. The chat keeps a copy, which every request built from it carries through the one prompt builder.
extension ChatPresenter {
    /// The personas a chat can be given, newest first.
    var personas: [Persona] { dependencies.personaStore.personas }

    /// The role the open chat was given, if any.
    var chatPersona: ChatPersona? { viewModel.conversation.persona }

    /// Whether the open chat's persona can still be chosen or removed: only until its first message, like the
    /// other conditions a chat starts under.
    var canChoosePersona: Bool {
        viewModel.conversation.messages.isEmpty
    }

    /// Whether choosing a persona is offered: in a new chat, with one saved to choose or one chosen to remove.
    var offersPersonas: Bool {
        isNewChat && (!personas.isEmpty || chatPersona != nil)
    }

    /// Whether the open chat uses this persona as it now stands.
    func isChosen(_ persona: Persona) -> Bool {
        chatPersona == persona.snapshot
    }

    /// Gives the chat that has not yet begun a persona, or none with `nil`. The chat takes a copy of the persona's
    /// name and instructions, and switches to the model and the effort it prefers where the server offers that model
    /// and the model chosen can think. Both are for this chat alone: neither the model saved for new chats nor the
    /// effort saved for every chat is changed. A chat that has begun keeps what it has.
    func choosePersonaAction(_ id: Persona.ID?) {
        guard canChoosePersona else {
            return
        }
        guard let id else {
            viewModel.conversation = viewModel.conversation.withPersona(nil)
            return
        }
        guard let persona = personas.first(where: { $0.id == id }) else {
            return
        }
        viewModel.conversation = viewModel.conversation.withPersona(persona.snapshot)
        if let model = dependencies.modelStore.model(for: persona.modelID) {
            viewModel.selectedModel = model
        }
        if let level = persona.thinkingLevel, viewModel.selectedModel?.canThink == true {
            viewModel.isResearchMode = false
            viewModel.chatThinkingLevel = level
        }
    }
}
