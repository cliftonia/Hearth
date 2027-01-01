import Foundation

/// The words a shared chat lists a reply's cited passages with.
public struct DocumentSourceWording: Sendable {
    /// The heading over them.
    public let heading: String
    /// Where in its file a passage is, as "p. 12" or "passage 3".
    public let place: @Sendable (DocumentSource) -> String

    public init(heading: String, place: @escaping @Sendable (DocumentSource) -> String) {
        self.heading = heading
        self.place = place
    }

    /// Plain English, for where no words are given, as in a test. The app gives its own.
    public static let plain = DocumentSourceWording(heading: "From your files") { source in
        source.page.map { "p. \($0)" } ?? "passage \(source.ordinal)"
    }

    /// One cited passage on a line: its number, its file's name and where in the file it is.
    func line(for source: DocumentSource) -> String {
        "[\(source.number)] \(source.name.singleLine), \(place(source))"
    }
}

/// Tells which of the passages a turn was given its reply cited, so that they can be kept with the reply and
/// shown under it.
///
/// The passages found for a question are numbered in the prompt, on from any web results given above them, and the
/// model is asked to mark what it takes from one as `[n]`. Once the reply is written, every number in it that is a
/// passage's becomes a source; passages the reply did not cite are dropped, and so are numbers nothing stands behind.
public enum DocumentCitations {
    /// The passages a reply cited, in the order of their numbers.
    ///
    /// - Parameters:
    ///   - text: The reply as the model wrote it.
    ///   - passages: The passages the turn was given, in the order they were numbered.
    ///   - firstNumber: The number the first of them was given.
    public static func sources(citedIn text: String, passages: [DocumentPassage], firstNumber: Int) -> [DocumentSource] {
        guard !passages.isEmpty else {
            return []
        }
        return ResearchCitationTransformer().citedNumbers(in: text).sorted().compactMap { number in
            let place = number - firstNumber
            return passages.indices.contains(place) ? DocumentSource(number: number, passage: passages[place]) : nil
        }
    }
}
