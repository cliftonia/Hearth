import Foundation
import HearthCore

/// What a project keeps of one of its reference files: its name and how much is in it. The text itself is kept in a
/// file of its own (`ProjectDocumentProvider`) and read only when a chat needs it, so that a library of books does
/// not have to be read every time the app starts.
public struct ProjectDocument: Identifiable, Hashable, Codable, Sendable {
    public let id: AttachedDocument.ID
    public let name: String
    /// How long the text is, in characters: what the prompt's allowance is measured in.
    public let characterCount: Int
    public let wordCount: Int
    /// How many pages the text is divided into; `nil` for a file without pages.
    public let pageCount: Int?
    /// What the text comes to (`MeaningVector.fingerprint`), which tells whether the passages read from it for
    /// searching by meaning are still its own.
    public let fingerprint: UInt64

    public init(id: AttachedDocument.ID, name: String, characterCount: Int, wordCount: Int, pageCount: Int?, fingerprint: UInt64) {
        self.id = id
        self.name = name
        self.characterCount = characterCount
        self.wordCount = wordCount
        self.pageCount = pageCount
        self.fingerprint = fingerprint
    }

    /// The record of a file, measured from its text.
    public init(describing document: AttachedDocument) {
        self.init(
            id: document.id,
            name: document.name,
            characterCount: document.text.count,
            wordCount: document.text.split(whereSeparator: \.isWhitespace).count,
            pageCount: DocumentPages.pageCount(of: document.text),
            fingerprint: MeaningVector.fingerprint(document.text)
        )
    }

    private enum LegacyKeys: String, CodingKey {
        case text
    }

    /// A file saved while projects still held the text itself is measured from that text; one saved before a
    /// figure was kept is read with nothing for it.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(AttachedDocument.ID.self, forKey: .id)
        let name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        if let text = try decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(String.self, forKey: .text) {
            self.init(describing: AttachedDocument(id: id, name: name, text: text))
            return
        }
        self.init(
            id: id,
            name: name,
            characterCount: try container.decodeIfPresent(Int.self, forKey: .characterCount) ?? 0,
            wordCount: try container.decodeIfPresent(Int.self, forKey: .wordCount) ?? 0,
            pageCount: try container.decodeIfPresent(Int.self, forKey: .pageCount),
            fingerprint: try container.decodeIfPresent(UInt64.self, forKey: .fingerprint) ?? 0
        )
    }
}

/// One passage of a reference file, as it is found for a question and quoted to the model.
public struct DocumentPassage: Hashable, Sendable {
    public let documentID: AttachedDocument.ID
    /// The file's name.
    public let name: String
    /// Where the passage stands among the file's passages, counting from one.
    public let ordinal: Int
    /// The page the passage begins on, counting from one; `nil` for a file without pages.
    public let page: Int?
    public let text: String

    public init(documentID: AttachedDocument.ID, name: String, ordinal: Int, page: Int?, text: String) {
        self.documentID = documentID
        self.name = name
        self.ordinal = ordinal
        self.page = page
        self.text = text
    }

    /// Every passage of a file, in order. The cutting is `PassageFinder`'s, so that a passage found by its meaning
    /// is the very one the search by words would weigh.
    public static func all(of document: AttachedDocument) -> [DocumentPassage] {
        let parts = PassageFinder().passages(of: document.text)
        return zip(parts, DocumentPages.pages(of: parts)).enumerated().map { index, part in
            DocumentPassage(documentID: document.id, name: document.name, ordinal: index + 1, page: part.1, text: part.0)
        }
    }
}

/// What a chat is given of its project's reference files for one turn.
public enum ProjectFiles: Sendable, Equatable {
    /// Nothing: the project has no files, or none could be read.
    case nothing
    /// The files' whole texts, of which the prompt quotes what its allowance holds, chosen by the words they share
    /// with the question when they are too long for it.
    case texts([AttachedDocument])
    /// The passages nearest in meaning to the question, nearest first, which the prompt numbers for citing.
    case passages([DocumentPassage])
}

/// A passage of a reference file that a reply cited, kept with the reply so that it can be shown under it.
public struct DocumentSource: Identifiable, Hashable, Codable, Sendable {
    /// The most characters kept of the passage.
    public static let excerptLength = 200

    /// The number the reply cites it by, as `[3]`.
    public let number: Int
    public let documentID: AttachedDocument.ID
    /// The file's name as it was when the reply was written.
    public let name: String
    /// The page the passage begins on, counting from one; `nil` for a file without pages.
    public let page: Int?
    /// Where the passage stands among the file's passages, counting from one.
    public let ordinal: Int
    /// The passage's first words, on one line: shown when the file itself has since gone.
    public let excerpt: String

    public var id: Int { number }

    public init(number: Int, documentID: AttachedDocument.ID, name: String, page: Int?, ordinal: Int, excerpt: String) {
        self.number = number
        self.documentID = documentID
        self.name = name
        self.page = page
        self.ordinal = ordinal
        self.excerpt = excerpt
    }

    /// The passage itself, whole, cut from its file's text as the file stands now; `nil` when the file no longer
    /// has a passage at that place that begins as this one did, as after it was replaced by another of its name.
    public func passage(in text: String) -> String? {
        let parts = PassageFinder().passages(of: text)
        guard parts.indices.contains(ordinal - 1), parts[ordinal - 1].collapsingWhitespace.hasPrefix(excerpt) else {
            return nil
        }
        return parts[ordinal - 1].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The source a passage becomes once a reply has cited it by the given number.
    public init(number: Int, passage: DocumentPassage) {
        self.init(
            number: number,
            documentID: passage.documentID,
            name: passage.name,
            page: passage.page,
            ordinal: passage.ordinal,
            excerpt: String(passage.text.collapsingWhitespace.prefix(Self.excerptLength))
        )
    }
}
