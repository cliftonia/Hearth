import Foundation
import HearthDomain
import PDFKit
import UIKit

/// A file that was picked and not taken in, and why.
struct FileRefusal: Hashable, Sendable {
    let name: String
    let kind: FileRefusalKind
}

/// What became of the files that were picked: the text of those that could be read, and the rest with the reason.
struct DocumentLoadResult: Sendable {
    let documents: [AttachedDocument]
    /// What a project keeps of each file read, measured here, away from the screen: a book takes a moment to
    /// measure.
    let records: [ProjectDocument]
    let refusals: [FileRefusal]

    init(documents: [AttachedDocument] = [], refusals: [FileRefusal] = []) {
        self.documents = documents
        records = documents.map(ProjectDocument.init(describing:))
        self.refusals = refusals
    }
}

/// Reads the text out of picked files: PDFs page by page through PDFKit, RTF through the system's reader, web pages
/// through the app's own reading of HTML, and anything else as plain text (`FileTextReader`), which covers
/// Markdown, code, JSON, XML and CSV. A Word document is not read: the system has no reader for it on an iPhone.
enum DocumentLoader {
    /// The largest file, other than a PDF, that is opened at all: more than the longest text allowed can take in
    /// any encoding, so that a film picked by mistake is not read into memory to be refused.
    private static let maximumFileBytes = 32 * 1024 * 1024
    private static let webPageExtensions: Set<String> = ["html", "htm", "xhtml"]

    /// The text of each file that could be read, and why each of the others could not.
    static func load(from urls: [URL]) async -> DocumentLoadResult {
        var documents: [AttachedDocument] = []
        var refusals: [FileRefusal] = []
        for url in urls {
            switch text(at: url) {
            case .success(let text):
                documents.append(AttachedDocument(name: url.lastPathComponent, text: text))
            case .failure(let kind):
                refusals.append(FileRefusal(name: url.lastPathComponent, kind: kind))
            }
        }
        return DocumentLoadResult(documents: documents, refusals: refusals)
    }

    /// Files that cannot be read, or hold no text, are left out of the result.
    static func documents(from urls: [URL]) async -> [AttachedDocument] {
        await load(from: urls).documents
    }

    private static func text(at url: URL) -> Result<String, FileRefusalKind> {
        // Files chosen from outside the app's own folder are only readable inside this access window.
        let isScoped = url.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        let kind = url.pathExtension.lowercased()
        if kind == "pdf" {
            return pdfText(at: url)
        }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= maximumFileBytes else {
            return .failure(.tooLong)
        }
        guard let data = try? Data(contentsOf: url) else {
            return .failure(.unreadable)
        }
        if kind == "rtf" {
            let options: [NSAttributedString.DocumentReadingOptionKey: Any] = [.documentType: NSAttributedString.DocumentType.rtf]
            guard let read = try? NSAttributedString(data: data, options: options, documentAttributes: nil) else {
                return .failure(.unreadable)
            }
            return FileTextReader.checked(read.string)
        }
        return FileTextReader.text(from: data).flatMap { text in
            // A web page is read as its words, by the reader the app has for pages, which fetches nothing.
            let words = webPageExtensions.contains(kind) ? HTMLTextTransformer().text(from: text, maximumLength: FileTextReader.maximumLength + 1) : text
            return FileTextReader.checked(words)
        }
    }

    /// A PDF's text with its pages kept apart (`DocumentPages`), so that a passage of it knows its page. One that
    /// is locked cannot be read, and one with no text on any page is pictures of pages, which are not read.
    private static func pdfText(at url: URL) -> Result<String, FileRefusalKind> {
        guard let document = PDFDocument(url: url), !document.isLocked else {
            return .failure(.unreadable)
        }
        // Read a page at a time, and no further once the pages are together longer than a file may be.
        guard case .success(let pages) = FileTextReader.pageTexts(count: document.pageCount, page: { document.page(at: $0)?.string ?? "" }) else {
            return .failure(.tooLong)
        }
        guard pages.contains(where: { page in page.contains { !$0.isWhitespace } }) else {
            return .failure(pages.isEmpty ? .unreadable : .scanned)
        }
        return FileTextReader.checked(DocumentPages.text(ofPages: pages), keepsEnd: true)
    }
}
