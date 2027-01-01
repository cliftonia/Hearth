import Foundation

/// How fast and how long one attempt at a reply was, from the figures the server gives when the reply ends. Every
/// figure is `nil` where it is not known: a server, or a model run elsewhere, may report some of them or none.
public struct ReplyStatistics: Hashable, Codable, Sendable {
    /// How many tokens the model wrote.
    public let outputTokens: Int?
    /// How long the model took to write them, in seconds.
    public let generationSeconds: Double?
    /// How many tokens the model was given to read.
    public let promptTokens: Int?
    /// How long the first word, of reasoning or of the reply, took to arrive after the turn began, in seconds.
    public let firstWordSeconds: Double?

    public init(outputTokens: Int? = nil, generationSeconds: Double? = nil, promptTokens: Int? = nil, firstWordSeconds: Double? = nil) {
        self.outputTokens = outputTokens
        self.generationSeconds = generationSeconds
        self.promptTokens = promptTokens
        self.firstWordSeconds = firstWordSeconds
    }

    /// Whether the server reported nothing at all. The time to the first word is the app's own measure, and is
    /// not kept by itself.
    public var isEmpty: Bool {
        outputTokens == nil && generationSeconds == nil && promptTokens == nil
    }

    /// These figures with those of a later call to the model in the same turn: a reply that stopped to search the
    /// web is written over several calls. What was written and how long it took are summed; what the model was
    /// given to read is the last call's, which holds all that went before it.
    public func adding(_ later: ReplyStatistics) -> ReplyStatistics {
        ReplyStatistics(
            outputTokens: Self.sum(outputTokens, later.outputTokens),
            generationSeconds: Self.sum(generationSeconds, later.generationSeconds),
            promptTokens: later.promptTokens ?? promptTokens,
            firstWordSeconds: firstWordSeconds ?? later.firstWordSeconds
        )
    }

    /// The same figures with the time the first word took.
    public func timed(firstWordSeconds: Double?) -> ReplyStatistics {
        ReplyStatistics(outputTokens: outputTokens, generationSeconds: generationSeconds, promptTokens: promptTokens, firstWordSeconds: firstWordSeconds)
    }

    /// The sum of what is known; `nil` only when neither is.
    private static func sum<Value: AdditiveArithmetic>(_ first: Value?, _ second: Value?) -> Value? {
        guard let first else {
            return second
        }
        return first + (second ?? .zero)
    }
}
