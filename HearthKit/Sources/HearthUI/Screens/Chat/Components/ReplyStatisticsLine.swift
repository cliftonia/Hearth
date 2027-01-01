import HearthDomain
import SwiftUI

/// One quiet line saying how fast and how long a finished reply was: under the reply when asked for, and under
/// each model's name where two answers are compared.
struct ReplyStatisticsLine: View {
    let parts: ReplyStatisticsFormatter.Parts

    var body: some View {
        Text(verbatim: parts.caption)
            .font(.hearth(.footnote))
            .foregroundStyle(HearthColor.mute)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(parts.spokenCaption)
    }
}

extension ReplyStatisticsFormatter.Parts {
    /// The figures in a line, the known ones only: "42 tokens/s · 512 tokens · 1,204 in prompt · first word 0.8 s".
    var caption: String {
        [
            tokensPerSecond.map(Strings.statisticsSpeed),
            outputTokens.map(Strings.statisticsTokens(number:)),
            promptTokens.map(Strings.statisticsPrompt(number:)),
            firstWordSeconds.map(Strings.statisticsFirstWord)
        ]
        .compactMap(\.self)
        .joined(separator: " · ")
    }

    /// The same figures as a sentence, with nothing shortened, for VoiceOver.
    var spokenCaption: String {
        [
            tokensPerSecond.map(Strings.statisticsSpeedSpoken),
            outputTokens.map(Strings.statisticsTokensSpoken(number:)),
            promptTokens.map(Strings.statisticsPromptSpoken(number:)),
            firstWordSeconds.map(Strings.statisticsFirstWordSpoken)
        ]
        .compactMap(\.self)
        .joined(separator: ", ")
    }
}
