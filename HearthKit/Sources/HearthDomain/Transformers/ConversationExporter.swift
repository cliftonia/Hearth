import Foundation

/// Writes a conversation out as Markdown, ready to share.
public struct ConversationExporter: Sendable {
    private let userLabel: String
    private let assistantLabel: String
    private let untitled: String
    private let files: DocumentSourceWording

    /// - Parameters:
    ///   - userLabel: The heading over each of the user's messages.
    ///   - assistantLabel: The heading over each reply.
    ///   - untitled: The title used when the conversation has none.
    ///   - files: The words the passages of reference files a reply cited are listed with.
    public init(userLabel: String, assistantLabel: String, untitled: String, files: DocumentSourceWording = .plain) {
        self.userLabel = userLabel
        self.assistantLabel = assistantLabel
        self.untitled = untitled
        self.files = files
    }

    /// The title as a heading, then each message under its speaker's label, with the names of attached files, numbered
    /// sources, and the passages of reference files it cited under their heading. A reply that cited passages
    /// lists its web sources without numbers: its passages took some of the numbers it cites, so a source's
    /// place in the list is no longer the number it was cited by.
    public func markdown(for conversation: Conversation) -> String {
        let title = "# " + (conversation.title.isEmpty ? untitled : conversation.title)
        let turns = conversation.messages.filter { !$0.isEmpty }.map { message in
            let label = message.role == .user ? userLabel : assistantLabel
            let files = message.documents.map { "_\($0.name)_" }
            let isNumbered = message.documentSources.isEmpty
            let sources = message.sources.enumerated().map { index, source in
                "\(isNumbered ? "\(index + 1)." : "-") [\(source.title)](\(source.url.absoluteString))"
            }
            let cited = message.documentSources.map { "- \(self.files.line(for: $0))" }
            let passages = cited.isEmpty ? [] : ["\(self.files.heading):\n" + cited.joined(separator: "\n")]
            return (["**\(label)**"] + files + [message.text] + sources + passages).filter { !$0.isEmpty }.joined(separator: "\n\n")
        }
        return ([title] + turns).joined(separator: "\n\n") + "\n"
    }
}
