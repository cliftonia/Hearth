import Foundation

// Asking before a chat is sent to anyone but the user's own server, and the privacy policy.
// swiftlint:disable line_length
extension Strings {
    static func consentTitle(recipient: String) -> String {
        String(localized: "consent.title", defaultValue: "Send this chat to \(recipient)?", bundle: .module)
    }
    static func consentMessage(recipient: String) -> String {
        String(localized: "consent.message", defaultValue: "This model does not run on your own server. Your messages, attached files and pictures, and any instructions, memories, project files and search results used in the reply will go to \(recipient), under its own terms and privacy policy. Hearth asks once for each service.", bundle: .module)
    }
    static let consentAllow = String(localized: "consent.allow", defaultValue: "Allow", bundle: .module)
    static let consentRefuse = String(localized: "consent.refuse", defaultValue: "Not now", bundle: .module)
    static let consentServerCloud = String(localized: "consent.serverCloud", defaultValue: "Ollama Cloud", bundle: .module)
    static let errorConsentNeeded = String(localized: "consent.needed", defaultValue: "You have not yet allowed chats to go to this model's service. Type a message to it in a chat, and Hearth will ask.", bundle: .module)
    static let privacyPolicy = String(localized: "settings.privacyPolicy", defaultValue: "Privacy policy", bundle: .module)
}
// swiftlint:enable line_length
