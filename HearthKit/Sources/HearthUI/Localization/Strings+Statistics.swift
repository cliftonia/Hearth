import Foundation

// How fast and how long a finished reply was, as the line under it says and as VoiceOver reads it.
extension Strings {
    static let replyDetails = String(localized: "statistics.action", defaultValue: "Speed and size", bundle: .module)

    static func statisticsSpeed(_ speed: String) -> String {
        String(localized: "statistics.speed", defaultValue: "\(speed) tokens/s", bundle: .module)
    }

    static func statisticsTokens(number: Int) -> String {
        String(localized: "statistics.tokens", defaultValue: "\(number) tokens", bundle: .module) // one: "\(number) token"
    }

    static func statisticsPrompt(number: Int) -> String {
        String(localized: "statistics.prompt", defaultValue: "\(number) in prompt", bundle: .module)
    }

    static func statisticsFirstWord(_ time: String) -> String {
        String(localized: "statistics.firstWord", defaultValue: "first word \(time) s", bundle: .module)
    }

    static func statisticsSpeedSpoken(_ speed: String) -> String {
        String(localized: "statistics.speedSpoken", defaultValue: "\(speed) tokens per second", bundle: .module)
    }

    static func statisticsTokensSpoken(number: Int) -> String {
        String(localized: "statistics.tokensSpoken", defaultValue: "\(number) tokens written", bundle: .module) // one: "\(number) token written"
    }

    static func statisticsPromptSpoken(number: Int) -> String {
        String(localized: "statistics.promptSpoken", defaultValue: "\(number) tokens in the prompt", bundle: .module) // one: "\(number) token in the prompt"
    }

    static func statisticsFirstWordSpoken(_ time: String) -> String {
        String(localized: "statistics.firstWordSpoken", defaultValue: "first word after \(time) seconds", bundle: .module)
    }
}
