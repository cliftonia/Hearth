import Foundation
import HearthCore

/// What comparing the attempts at one reply rests on: which two a comparison opens on, how one side steps to
/// another attempt, and whether the attempts were written by more than one model.
public enum ReplyComparison {
    /// The two attempts a comparison opens on, each as its place among them all counting from zero: the one shown
    /// in the chat and the one before it, in the order they were made. With the first attempt shown they are the
    /// first two. `nil` for a reply with fewer than two attempts, which has nothing to compare.
    public static func openingPair(versionIndex: Int, count: Int) -> (leading: Int, trailing: Int)? {
        guard count > 1 else {
            return nil
        }
        let shown = versionIndex.clamped(to: 0...count - 1)
        return shown == 0 ? (0, 1) : (shown - 1, shown)
    }

    /// The place a side of the comparison shows after stepping by the given number of attempts, kept within them.
    public static func stepped(from index: Int, by offset: Int, count: Int) -> Int {
        (index + offset).clamped(to: 0...max(count - 1, 0))
    }

    /// Whether the attempts at a reply are not all known to be by one model: two models wrote them, or some were
    /// written before the model was kept. Only then is the model worth naming beside the reply.
    public static func isByMoreThanOneModel(_ message: Message) -> Bool {
        Set(message.allVersions.map(\.modelID)).count > 1
    }

    /// The name of the model that wrote the shown attempt, where the attempts are by more than one; `nil` where
    /// they are all by one, and where the shown one was written before the model was kept.
    public static func shownModelName(of message: Message) -> String? {
        guard isByMoreThanOneModel(message) else {
            return nil
        }
        return modelName(message.modelID)
    }

    /// A model's name as it is shown, from its identifier alone, so that a model the server no longer offers is
    /// still named.
    public static func modelName(_ id: ChatModel.ID?) -> String? {
        id.map { ChatModel(id: $0).displayName }
    }
}
