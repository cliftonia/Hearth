import Foundation

// How much of the cloud plan is used: the ring in the chat's bar, the sheet it opens, and the key for asking, on the
// servers page of the settings.
// swiftlint:disable line_length
extension Strings {
    static let usageTitle = String(localized: "usage.title", defaultValue: "Usage", bundle: .module)
    static let usageRefresh = String(localized: "usage.refresh", defaultValue: "Refresh", bundle: .module)
    static let usageRingLabel = String(localized: "usage.ring.label", defaultValue: "Cloud usage", bundle: .module)
    static let usageRingUnknown = String(localized: "usage.ring.unknown", defaultValue: "–", bundle: .module)
    static let usageSession = String(localized: "usage.session", defaultValue: "Current session", bundle: .module)
    static let usageWeekly = String(localized: "usage.weekly", defaultValue: "Weekly limits", bundle: .module)
    static let usageAllModels = String(localized: "usage.allModels", defaultValue: "All models", bundle: .module)
    static let usageAllowance = String(localized: "usage.allowance", defaultValue: "Plan allowance", bundle: .module)
    static let usageIncluded = String(localized: "usage.included", defaultValue: "Included with your plan", bundle: .module)
    static let usageCredits = String(localized: "usage.credits", defaultValue: "Credits", bundle: .module)
    static let usageBalance = String(localized: "usage.balance", defaultValue: "Current balance", bundle: .module)
    static let usageWeek = String(localized: "usage.week", defaultValue: "Last 7 days", bundle: .module)
    static let usageRequests = String(localized: "usage.requests", defaultValue: "Requests", bundle: .module)
    static let usageTokens = String(localized: "usage.tokens", defaultValue: "Tokens", bundle: .module)
    static let usageCost = String(localized: "usage.cost", defaultValue: "Cost", bundle: .module)
    static let usageNotChecked = String(localized: "usage.notChecked", defaultValue: "Not checked yet.", bundle: .module)
    static let usageNoLimits = String(localized: "usage.noLimits", defaultValue: "Ollama reported no limits for this plan.", bundle: .module)
    static let usageNote = String(localized: "usage.note", defaultValue: "From your Ollama account, for cloud models only. Hearth asks at most once a minute.", bundle: .module)
    static let usageFailedNoKey = String(localized: "usage.failed.noKey", defaultValue: "Add your Ollama key in Settings, under Servers.", bundle: .module)
    static let usageFailedKeyRefused = String(localized: "usage.failed.keyRefused", defaultValue: "Ollama did not accept the key. Check it in Settings, under Servers.", bundle: .module)
    static let usageFailedTooOften = String(localized: "usage.failed.tooOften", defaultValue: "Ollama was asked too often. Try again in a minute.", bundle: .module)
    static let usageFailedUnavailable = String(localized: "usage.failed.unavailable", defaultValue: "Usage could not be loaded. Try again later.", bundle: .module)
    static let cloudKeyHeader = String(localized: "cloudKey.header", defaultValue: "Cloud Usage", bundle: .module)
    static let cloudKeyTitle = String(localized: "cloudKey.title", defaultValue: "Ollama API key", bundle: .module)
    static let cloudKeyPlaceholder = String(localized: "cloudKey.placeholder", defaultValue: "Paste your key here", bundle: .module)
    static let cloudKeyShow = String(localized: "cloudKey.show", defaultValue: "Show key", bundle: .module)
    static let cloudKeyHide = String(localized: "cloudKey.hide", defaultValue: "Hide key", bundle: .module)
    static let cloudKeyFooter = String(localized: "cloudKey.footer", defaultValue: "Optional. With a key, Hearth shows how much of your Ollama cloud plan is used while a cloud model is chosen. The key is kept in this device's Keychain, sent only to ollama.com, and never synced.", bundle: .module)
    static let cloudKeyCreate = String(localized: "cloudKey.create", defaultValue: "Create a key on ollama.com", bundle: .module)
    static let cloudKeyWorks = String(localized: "cloudKey.works", defaultValue: "Key saved. Ollama accepted it.", bundle: .module)
    static let cloudKeyFailed = String(localized: "cloudKey.failed", defaultValue: "The key could not be saved.", bundle: .module)

    /// What VoiceOver says of the ring: how full the fullest limit is.
    static func usageRingValue(number: Int) -> String {
        String(localized: "usage.ring.value", defaultValue: "\(number) percent used", bundle: .module)
    }

    /// The share is given already written as a percentage, as the user's region writes one, so no percent sign stands here.
    static func usagePercentUsed(share: String) -> String {
        String(localized: "usage.percentUsed", defaultValue: "\(share) used", bundle: .module)
    }

    static func usageResetsAt(time: String) -> String {
        String(localized: "usage.resetsAt", defaultValue: "Resets at \(time)", bundle: .module)
    }

    static func usageResetsOn(day: String) -> String {
        String(localized: "usage.resetsOn", defaultValue: "Resets \(day)", bundle: .module)
    }

    static func usageUpdated(time: String) -> String {
        String(localized: "usage.updated", defaultValue: "Updated at \(time)", bundle: .module)
    }

    static func usageAllowanceLeft(left: String, whole: String) -> String {
        String(localized: "usage.allowanceLeft", defaultValue: "\(left) of \(whole) left", bundle: .module)
    }
}
// swiftlint:enable line_length
