import Foundation
@testable import HearthDomain

extension Project {
    /// A project that keeps the records of the given files, as one does whose texts are kept apart from it.
    static func holding(_ files: [AttachedDocument], name: String = "Garden", instructions: String = "") -> Project {
        Project(name: name, instructions: instructions, documents: files.map(ProjectDocument.init(describing:)))
    }
}

extension ProjectFilesProvider {
    /// Every project's files are the given ones, and none is searched by meaning.
    static func holding(_ files: [AttachedDocument]) -> ProjectFilesProvider {
        ProjectFilesProvider(texts: { _ in files })
    }
}
