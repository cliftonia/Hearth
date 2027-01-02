import Foundation
import HearthDomain

// Asking before a chat's words first go to anyone but the user's own server.
extension ChatPresenter {
    /// Whether the user must first agree to have the chat sent where the model is. They are then asked, and what was
    /// to be done is done once they agree. Nothing has been sent or cleared by then, so refusing loses nothing.
    func asksConsent(for model: ChatModel, before action: @escaping @MainActor () async -> Void) -> Bool {
        guard let recipient = dependencies.modelStore.cloud.consentNeeded(for: model) else {
            return false
        }
        actionAwaitingConsent = action
        viewModel.consentRecipient = recipient
        viewModel.isAskingConsent = true
        return true
    }

    /// The user agrees: it is remembered for every chat with the same recipient, and what was waiting goes on.
    func giveConsentAction() async {
        guard let recipient = viewModel.consentRecipient, let action = actionAwaitingConsent else {
            return
        }
        actionAwaitingConsent = nil
        dependencies.modelStore.cloud.allow(recipient)
        await action()
    }

    /// The user does not agree: what was waiting is given up, and the message is still in the composer.
    /// So it is when the chat or the message changes while the question stands: only what was seen may be sent.
    func refuseConsentAction() {
        actionAwaitingConsent = nil
        viewModel.isAskingConsent = false
    }

    /// Whom the chat would go to, by the name it has elsewhere in the app.
    var consentRecipientName: String {
        switch viewModel.consentRecipient {
        case .provider(let provider):
            provider.title(custom: customProviderName)
        case .serverCloud, nil:
            Strings.consentServerCloud
        }
    }
}
