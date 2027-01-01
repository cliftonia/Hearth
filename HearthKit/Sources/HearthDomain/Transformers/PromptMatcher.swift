import Foundation

/// Finds the saved prompts the composer offers for what is being written.
public struct PromptMatcher: Sendable {
    /// What a draft begins with to ask for a saved prompt.
    public static let trigger: Character = "/"

    public init() {}

    /// The prompts to offer, in the order they are kept.
    ///
    /// A draft asks for a prompt while it begins with a slash and holds no space or line break. What follows the
    /// slash is looked for anywhere in each prompt's name, whatever its case; a slash alone offers every prompt.
    /// Any other draft offers none.
    public func matches(for draft: String, in prompts: [SavedPrompt]) -> [SavedPrompt] {
        guard draft.first == Self.trigger, !draft.contains(where: \.isWhitespace) else {
            return []
        }
        let query = draft.dropFirst()
        guard !query.isEmpty else {
            return prompts
        }
        return prompts.filter { $0.name.range(of: query, options: .caseInsensitive) != nil }
    }
}
