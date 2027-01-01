import Foundation

/// What is to be done about a chat that has grown long: which of its messages are condensed into a summary, and
/// the message the chat is sent from afterwards.
public struct CompactionPlan: Sendable, Equatable {
    /// The messages to summarise, oldest first: everything now sent that comes before the first kept message.
    public let summarised: [Message]
    /// The summary already standing before those messages, which the new one takes the place of; `nil` for none.
    public let previousSummary: String?
    /// The first message still sent word for word, which is to carry the new summary.
    public let firstKeptID: Message.ID
}

/// Decides how much of a long chat the model is still sent, and when its older turns are due to be summarised.
///
/// A chat sent whole asks the server for a larger and larger size as it grows, which makes a local server slow and
/// a cloud plan costly. So once a chat is long its older turns are condensed into a summary, kept on the first
/// message still sent word for word (`Message.contextSummary`), and later requests carry that summary and the
/// messages from there on. The saved chat itself is never shortened.
public enum ChatCompactor {
    /// The most tokens of conversation sent before the older turns are summarised, whatever the model could take.
    public static let maximumTokens = 24_000
    /// The most tokens of recent conversation kept word for word when the rest is summarised.
    public static let maximumTailTokens = 8000

    /// How much is sent before summarising: `maximumTokens`, or three quarters of what the model can take in
    /// when that is known and is less.
    public static func threshold(limit: Int?) -> Int {
        guard let limit else {
            return maximumTokens
        }
        return min(maximumTokens, limit * 3 / 4)
    }

    /// The summary standing over the chat and the messages still sent: those from the last message that carries a
    /// summary onwards, or all of them when none does.
    public static func sent(of history: [Message]) -> (summary: String?, messages: [Message]) {
        guard let index = history.lastIndex(where: { $0.contextSummary != nil }) else {
            return (nil, history)
        }
        return (history[index].contextSummary, Array(history[index...]))
    }

    /// The message whose summary is in use, above which the chat says that earlier messages are summarised.
    public static func checkpointID(in history: [Message]) -> Message.ID? {
        history.last { $0.contextSummary != nil }?.id
    }

    /// What to summarise now; `nil` when the chat is short enough as it stands, or nothing older than its recent
    /// turns is left to summarise.
    ///
    /// The recent turns kept are the newest messages that fit `maximumTailTokens`, or a third of the threshold where
    /// a small model makes that less, and always the last message of the user's and whatever follows it. They begin
    /// with a message of the user's, so that no question is parted from its reply.
    ///
    /// What is summarised in one request is bounded too (`maximumSummarisedTokens`), since a server drops the start
    /// of a request larger than its model takes and the summary would then be kept as though it covered it all. A
    /// chat that is already many times too long, as an imported one can be, is summarised a piece at a time: the
    /// checkpoint is set where the piece ends, and each later reply summarises the next piece with the summary so far.
    ///
    /// - Parameters:
    ///   - limit: The most tokens the model can take in; `nil` when it is not known.
    ///   - writerLimit: The most the model that writes the summary can take in, when that is another model and it
    ///     is known. One request then carries no more than half of the smaller of the two.
    ///   - estimate: Roughly how many tokens a message takes up when sent.
    public static func plan(for history: [Message], limit: Int?, writerLimit: Int? = nil, estimate: (Message) -> Int) -> CompactionPlan? {
        let (summary, messages) = sent(of: history)
        let sizes = messages.map(estimate)
        let threshold = threshold(limit: limit)
        let summaryTokens = ContextRoom.tokens(characters: summary?.count ?? 0)
        guard sizes.reduce(summaryTokens, +) > threshold, let lastAsked = messages.lastIndex(where: { $0.role == .user }) else {
            return nil
        }
        var cut = messages.count
        var kept = 0
        while cut > 0, cut > lastAsked || kept + sizes[cut - 1] <= min(maximumTailTokens, threshold / 3) {
            cut -= 1
            kept += sizes[cut]
        }
        // The cut never lies beyond the user's last message, so there is always one of theirs to begin on.
        guard let first = messages[cut...].firstIndex(where: { $0.role == .user }), first > 0 else {
            return nil
        }
        // The span ends at the last of the user's messages before which it still fits; failing any, at the first.
        let budget = min(maximumSummarisedTokens(limit: limit), writerLimit.map { maximumSummarisedTokens(limit: $0) } ?? .max)
        var end = first
        var spanned = sizes[..<first].reduce(summaryTokens, +)
        while spanned > budget, let earlier = messages[..<end].lastIndex(where: { $0.role == .user }), earlier > 0 {
            spanned -= sizes[earlier..<end].reduce(0, +)
            end = earlier
        }
        return CompactionPlan(summarised: Array(messages[..<end]), previousSummary: summary, firstKeptID: messages[end].id)
    }

    /// The most tokens of conversation, the standing summary among them, that one request for a summary carries:
    /// half of what the model can take in, which leaves room for the request's own words and the summary written,
    /// or `maximumTokens` when that is not known.
    public static func maximumSummarisedTokens(limit: Int?) -> Int {
        limit.map { $0 / 2 } ?? maximumTokens
    }
}
