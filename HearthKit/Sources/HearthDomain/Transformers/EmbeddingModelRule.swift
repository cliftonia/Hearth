import Foundation

/// Which models the index of meanings may be made with: only those the user's own chat server runs itself, since
/// making it sends the words of every chat to the model.
public enum EmbeddingModelRule {
    /// What the server calls the ability to make vectors of texts.
    private static let capability = "embedding"
    /// What the name of a model made for it holds, where the server does not say what a model can do.
    private static let nameMark = "embed"
    /// How the server ends the name of a model it passes on to a remote host.
    private static let cloudSuffixes = [":cloud", "-cloud"]

    /// What is put before a text for a model that was taught to be told what the text is for.
    struct TaskPrefixes: Sendable, Equatable {
        /// Put before what is searched for.
        let query: String
        /// Put before a message that is read into the index.
        let document: String
    }

    /// The models known to want a prefix, by how their names begin, as their makers document them.
    private static let knownPrefixes: [(nameStart: String, prefixes: TaskPrefixes)] = [
        ("nomic-embed-text", TaskPrefixes(query: "search_query: ", document: "search_document: ")),
        ("mxbai-embed-large", TaskPrefixes(query: "Represent this sentence for searching relevant passages: ", document: ""))
    ]

    /// What is put before the texts sent to the model of this name; nothing for a model that is not known.
    static func prefixes(for name: String) -> TaskPrefixes {
        let lowered = name.trimmingCharacters(in: .whitespaces).lowercased()
        return knownPrefixes.first { lowered.hasPrefix($0.nameStart) }?.prefixes ?? TaskPrefixes(query: "", document: "")
    }

    /// Whether a model the server lists is one to offer: it says it makes vectors, or is named for it, and the
    /// server runs it itself.
    ///
    /// - Parameter isPassedOn: Whether the server passes the model's work on to a remote host.
    public static func offers(name: String, capabilities: [String]?, isPassedOn: Bool) -> Bool {
        let makesVectors = capabilities?.contains(capability) ?? false || name.lowercased().contains(nameMark)
        return makesVectors && !isPassedOn && allows(name)
    }

    /// Whether texts may be sent to the model of this name: never to one the server passes on to a remote host, and
    /// never to a cloud provider's.
    public static func allows(_ name: String) -> Bool {
        let lowered = name.trimmingCharacters(in: .whitespaces).lowercased()
        return !lowered.isEmpty && !cloudSuffixes.contains { lowered.hasSuffix($0) } && ModelAddress(id: ChatModel.ID(name)).source == .server
    }
}
