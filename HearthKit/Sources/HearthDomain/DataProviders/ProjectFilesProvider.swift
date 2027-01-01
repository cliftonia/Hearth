import Foundation

/// How a turn of a chat reaches its project's reference files, whose texts are kept apart from the project.
public struct ProjectFilesProvider: Sendable {
    /// The project's files with their texts, without any whose text cannot be read.
    public let texts: @Sendable (Project) async -> [AttachedDocument]
    /// The passages of the project's files nearest in meaning to the question, nearest first; `nil` when they
    /// cannot be told, as while searching by meaning is off, and the files are then searched by their words.
    public let nearestPassages: @Sendable (Project, _ question: String) async -> [DocumentPassage]?

    public init(
        texts: @escaping @Sendable (Project) async -> [AttachedDocument] = { _ in [] },
        nearestPassages: @escaping @Sendable (Project, _ question: String) async -> [DocumentPassage]? = { _, _ in nil }
    ) {
        self.texts = texts
        self.nearestPassages = nearestPassages
    }
}

public extension ProjectFilesProvider {
    /// The files kept by the given store, searched by meaning through the given one.
    static func live(projects: ProjectStore, meaningSearch: MeaningSearchStore) -> ProjectFilesProvider {
        ProjectFilesProvider(
            texts: { await projects.readableFiles(of: $0) },
            nearestPassages: { await meaningSearch.passages(of: $0, for: $1) }
        )
    }
}
