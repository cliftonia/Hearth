import Foundation

// Asking another model for a reply, and comparing the versions of a reply.
extension Strings {
    static let askAnotherModel = String(localized: "compare.askAnotherModel", defaultValue: "Ask another model", bundle: .module)
    static let chatModelMark = String(localized: "compare.chatModel", defaultValue: "This chat's model", bundle: .module)
    static let compareVersions = String(localized: "compare.action", defaultValue: "Compare versions", bundle: .module)
    static let compareTitle = String(localized: "compare.title", defaultValue: "Compare versions", bundle: .module)
    static let useThisAnswer = String(localized: "compare.use", defaultValue: "Use this answer", bundle: .module)
    static let compareShownInChat = String(localized: "compare.shown", defaultValue: "Shown in the chat", bundle: .module)

    static func compareVersion(number: Int) -> String {
        String(localized: "compare.version", defaultValue: "Version \(number)", bundle: .module)
    }

    static func useAnswer(from name: String) -> String {
        String(localized: "compare.useFrom", defaultValue: "Use the answer from \(name)", bundle: .module)
    }

    static func versionPosition(number: Int, total: Int, model: String) -> String {
        String(localized: "message.versionPositionModel", defaultValue: "Version \(number) of \(total), written by \(model)", bundle: .module)
    }
}
