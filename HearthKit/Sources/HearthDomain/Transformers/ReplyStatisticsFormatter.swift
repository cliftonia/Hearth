import Foundation

/// Works out what is worth showing of a reply's figures, and writes the numbers the way the user's region does.
/// The words around the numbers belong to the screen.
public struct ReplyStatisticsFormatter: Sendable {
    /// The figures of one reply as they are shown. Each is `nil` when it is not known or says nothing.
    public struct Parts: Equatable, Sendable {
        /// Tokens written each second, as a number in words: whole from ten up, to one decimal place below.
        public let tokensPerSecond: String?
        /// How many tokens the model wrote.
        public let outputTokens: Int?
        /// How many tokens the model was given to read.
        public let promptTokens: Int?
        /// How many seconds the first word took, to one decimal place below ten.
        public let firstWordSeconds: String?

        /// Whether there is nothing to show.
        public var isEmpty: Bool {
            tokensPerSecond == nil && outputTokens == nil && promptTokens == nil && firstWordSeconds == nil
        }
    }

    /// The value from which a number is written whole.
    private static let wholeNumberFloor = 10.0

    private let locale: Locale

    public init(locale: Locale = .current) {
        self.locale = locale
    }

    /// How many tokens the model wrote each second; `nil` when either figure is missing, or when the time is not
    /// more than nothing, which no speed can be worked out from.
    public static func tokensPerSecond(_ statistics: ReplyStatistics) -> Double? {
        guard let tokens = statistics.outputTokens, tokens > 0, let seconds = statistics.generationSeconds, seconds > 0 else {
            return nil
        }
        return Double(tokens) / seconds
    }

    /// What to show of the given figures. Without any figure from the server nothing is shown, the app's own
    /// measure of the first word included.
    public func parts(for statistics: ReplyStatistics?) -> Parts {
        guard let statistics, !statistics.isEmpty else {
            return Parts(tokensPerSecond: nil, outputTokens: nil, promptTokens: nil, firstWordSeconds: nil)
        }
        return Parts(
            tokensPerSecond: Self.tokensPerSecond(statistics).map(number),
            outputTokens: statistics.outputTokens.flatMap { $0 > 0 ? $0 : nil },
            promptTokens: statistics.promptTokens.flatMap { $0 > 0 ? $0 : nil },
            firstWordSeconds: statistics.firstWordSeconds.flatMap { $0 >= 0 ? number($0) : nil }
        )
    }

    /// A number written whole from ten up and to one decimal place below. A value that rounds up to ten is
    /// written whole as well, so that "10.0" is never shown.
    private func number(_ value: Double) -> String {
        let tenths = (value * 10).rounded() / 10
        let places = tenths >= Self.wholeNumberFloor ? 0 : 1
        return value.formatted(.number.precision(.fractionLength(places)).locale(locale))
    }
}
