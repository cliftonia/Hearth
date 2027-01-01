import Foundation

/// The rules for what may be kept as a saved prompt: a short name on one line that no other prompt has, some text,
/// and not too many of them.
public struct PromptRules: Sendable {
    /// The most prompts kept at once.
    public static let maximumCount = 100
    /// The most characters a prompt's name may hold.
    public static let maximumNameLength = SavedName.maximumLength
    /// The most characters a prompt's text may hold.
    public static let maximumTextLength = 4_000

    /// Names a new prompt.
    private let makeID: @Sendable () -> UUID

    public init(makeID: @escaping @Sendable () -> UUID = { UUID() }) {
        self.makeID = makeID
    }

    /// The prompts as they stand once one is added or changed, newest first, or why it cannot be kept.
    ///
    /// - Parameter id: The prompt being changed. `nil`, or one no longer in the list, adds a new prompt.
    public func saving(name: String, text: String, as id: SavedPrompt.ID?, in prompts: [SavedPrompt], now: Date) -> Result<[SavedPrompt], PromptRefusalKind> {
        let name = SavedName.normalised(name)
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let others = prompts.filter { $0.id != id }
        if let refusal = refusal(name: name, text: text, among: others) {
            return .failure(refusal)
        }
        // Only a new prompt needs room: one being changed already has its place, and keeps its identifier.
        let isChange = others.count < prompts.count
        guard isChange || prompts.count < Self.maximumCount else {
            return .failure(.full)
        }
        let kept = SavedPrompt(id: (isChange ? id : nil) ?? SavedPrompt.ID(makeID()), name: name, text: text, updatedAt: now)
        return .success([kept] + others)
    }

    /// Why a name and text cannot be kept beside the other prompts, if they cannot.
    private func refusal(name: String, text: String, among others: [SavedPrompt]) -> PromptRefusalKind? {
        if name.isEmpty {
            return .emptyName
        }
        if name.count > Self.maximumNameLength {
            return .nameTooLong
        }
        if text.isEmpty {
            return .emptyText
        }
        if text.count > Self.maximumTextLength {
            return .textTooLong
        }
        return SavedName.isTaken(name, among: others.map(\.name)) ? .duplicateName : nil
    }
}
