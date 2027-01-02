import Foundation

/// How hard OpenAI's and Gemini's own models are asked to think. Neither's list of models says which of them think
/// or what each may be told, and a model refuses a request that names a level it does not have, so what their
/// documents say of each family is kept here.
enum CloudEffort {
    /// Whether a model is known, by its name, to think before it replies.
    static func isKnownToThink(_ name: String, provider: CloudProviderKind) -> Bool {
        switch provider {
        case .openAI:
            matches(name, #"^(gpt-([5-9]|[1-9]\d)|o\d)"#) && !name.contains("chat")
        case .gemini:
            matches(name, #"^gemini-(2\.5|[3-9]|[1-9]\d|flash|pro|helium)"#)
        case .openRouter, .anthropic, .custom:
            false
        }
    }

    /// The level as the model takes it. With thinking off, a model that cannot stop is asked for the least it has.
    static func word(for level: ThinkingLevelKind, model name: String, provider: CloudProviderKind) -> String {
        let isPro = provider == .openAI && name.split(separator: "-").contains("pro")
        let least = isPro ? "medium" : "low"
        switch level {
        case .off:
            return !isPro && canStop(name, provider: provider) ? "none" : least
        case .low:
            return least
        case .medium, .high:
            return level.rawValue
        }
    }

    private static func canStop(_ name: String, provider: CloudProviderKind) -> Bool {
        switch provider {
        case .openAI:
            matches(name, #"^gpt-(5\.[1-6]|6-sol)"#)
        case .gemini:
            name.hasPrefix("gemini-2.5-flash")
        case .openRouter, .anthropic, .custom:
            false
        }
    }

    private static func matches(_ name: String, _ pattern: String) -> Bool {
        name.range(of: pattern, options: .regularExpression) != nil
    }
}
