import Foundation

// How much of the cloud plan is used: the ring in the chat's bar, the sheet it opens, and the key for asking, on the
// servers page of the settings. After them, the cloud providers the user reaches with keys of their own: their page
// in the settings, and what is said when one of them fails.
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

    static let cloudProviders = String(localized: "cloudProviders.title", defaultValue: "Cloud providers", bundle: .module)
    static let cloudProvidersNone = String(localized: "cloudProviders.none", defaultValue: "None set up", bundle: .module)
    static let cloudProvidersFooter = String(localized: "cloudProviders.footer", defaultValue: "Add your own key to chat with a provider's models. A chat with a cloud model sends that provider your messages, instructions, profile, memories, persona, attached files and pictures, project files, search results and research notes. The short requests Hearth makes beside a chat (titles, follow-up questions, summaries, Learn from this chat and Tidy memories) go to your own chat server when one is set, and to the provider only when none is. Keys are kept in this device's Keychain, sent only to their own provider, and never synced.", bundle: .module)
    static let cloudProviderOpenAI = String(localized: "cloudProviders.openAI", defaultValue: "OpenAI", bundle: .module)
    static let cloudProviderGemini = String(localized: "cloudProviders.gemini", defaultValue: "Google Gemini", bundle: .module)
    static let cloudProviderOpenRouter = String(localized: "cloudProviders.openRouter", defaultValue: "OpenRouter", bundle: .module)
    static let cloudProviderAnthropic = String(localized: "cloudProviders.anthropic", defaultValue: "Anthropic", bundle: .module)
    static let cloudProviderCustom = String(localized: "cloudProviders.custom", defaultValue: "Custom", bundle: .module)
    static let cloudProviderNoKey = String(localized: "cloudProviders.noKey", defaultValue: "No key", bundle: .module)
    static let cloudProviderNotSetUp = String(localized: "cloudProviders.notSetUp", defaultValue: "Not set up", bundle: .module)
    static let cloudProviderKeyless = String(localized: "cloudProviders.keyless", defaultValue: "Set up without a key", bundle: .module)
    static let cloudProviderKeySaved = String(localized: "cloudProviders.keySaved", defaultValue: "Key saved", bundle: .module)
    static let cloudProviderKeyRejected = String(localized: "cloudProviders.keyRejected", defaultValue: "Key rejected", bundle: .module)
    static let cloudProviderKeyUnreadable = String(localized: "cloudProviders.keyUnreadable", defaultValue: "Key could not be read", bundle: .module)
    static let cloudProviderUnreachable = String(localized: "cloudProviders.unreachable", defaultValue: "Could not reach", bundle: .module)
    static let cloudProviderKeyTitle = String(localized: "cloudProviders.keyTitle", defaultValue: "API key", bundle: .module)
    static let cloudProviderKeyOptional = String(localized: "cloudProviders.keyOptional", defaultValue: "API key (optional)", bundle: .module)
    static let cloudProviderSave = String(localized: "cloudProviders.save", defaultValue: "Save", bundle: .module)
    static let cloudProviderReplace = String(localized: "cloudProviders.replace", defaultValue: "Replace", bundle: .module)
    static let cloudProviderRemove = String(localized: "cloudProviders.remove", defaultValue: "Remove", bundle: .module)
    static let cloudProviderRemoveProvider = String(localized: "cloudProviders.removeProvider", defaultValue: "Remove provider", bundle: .module)
    static let cloudProviderTest = String(localized: "cloudProviders.test", defaultValue: "Test", bundle: .module)
    static let cloudProviderName = String(localized: "cloudProviders.name", defaultValue: "Name", bundle: .module)
    static let cloudProviderNamePlaceholder = String(localized: "cloudProviders.namePlaceholder", defaultValue: "My provider", bundle: .module)
    static let cloudProviderAddress = String(localized: "cloudProviders.address", defaultValue: "Address", bundle: .module)
    static let cloudProviderAddressFooter = String(localized: "cloudProviders.addressFooter", defaultValue: "The address its paths are under, such as https://example.com/v1. The service must speak the OpenAI chat format.", bundle: .module)
    static let cloudProviderPlainWarning = String(localized: "cloudProviders.plainWarning", defaultValue: "This address is not encrypted. Your key and messages are sent as plain text, which is only safe on your own network.", bundle: .module)
    static let cloudProviderInvalidKey = String(localized: "cloudProviders.invalidKey", defaultValue: "A key cannot be empty or have spaces in it.", bundle: .module)
    static let cloudProviderInvalidAddress = String(localized: "cloudProviders.invalidAddress", defaultValue: "That address is not valid.", bundle: .module)
    static let cloudProviderMissingName = String(localized: "cloudProviders.missingName", defaultValue: "Give the provider a name.", bundle: .module)
    static let cloudFailureNotSetUp = String(localized: "cloudFailure.notSetUp", defaultValue: "This model's provider is not set up. Add its key in Settings, under Cloud providers.", bundle: .module)
    static let cloudFailureKeyRejected = String(localized: "cloudFailure.keyRejected", defaultValue: "The provider rejected the key. Check it in Settings, under Cloud providers.", bundle: .module)
    static let cloudFailureLimitReached = String(localized: "cloudFailure.limitReached", defaultValue: "The provider's rate limit or quota was reached. Try again later, or check your plan with the provider.", bundle: .module)
    static let cloudFailureOutOfCredit = String(localized: "cloudFailure.outOfCredit", defaultValue: "No API credit left, or spending limit reached. Add credit on the provider's website; a ChatGPT subscription does not count.", bundle: .module)
    static let cloudFailureModelNotFound = String(localized: "cloudFailure.modelNotFound", defaultValue: "The provider does not have this model, or your key cannot use it. Choose another model.", bundle: .module)
    static let cloudFailureProviderTrouble = String(localized: "cloudFailure.providerTrouble", defaultValue: "The provider had a problem of its own. Try again in a moment.", bundle: .module)
    static let cloudFailureAddressRefused = String(localized: "cloudFailure.addressRefused", defaultValue: "The address must use HTTPS, unless it is on your own network.", bundle: .module)
    static let cloudFailureKeyUnreadable = String(localized: "cloudFailure.keyUnreadable", defaultValue: "The saved key could not be read. Unlock this device and try again.", bundle: .module)
    static let cloudFailureUnreachable = String(localized: "cloudFailure.unreachable", defaultValue: "Could not reach the provider. Check your internet connection.", bundle: .module)

    static func cloudProvidersCount(number: Int) -> String {
        String(localized: "cloudProviders.count", defaultValue: "\(number) set up", bundle: .module)
    }

    static func cloudProviderKeySaved(hint: String) -> String {
        String(localized: "cloudProviders.keySavedHint", defaultValue: "Key saved ••••\(hint)", bundle: .module)
    }

    static func cloudProviderWorks(modelCount: Int) -> String {
        String(localized: "cloudProviders.works", defaultValue: "It works · \(modelCount) models", bundle: .module) // one: "It works · \(modelCount) model"
    }
}
// swiftlint:enable line_length
