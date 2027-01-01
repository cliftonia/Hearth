import Foundation
import HearthDomain
@testable import HearthUI
import Testing
import UIKit

/// Reading picked files into text: each kind by its own reader, a PDF page by page, and what is not text refused
/// with the reason.
struct DocumentLoaderTests {
    /// A folder of files made for one test and removed after it.
    private final class Folder: Sendable {
        let url = FileManager.default.temporaryDirectory.appending(path: "hearth-files-\(UUID().uuidString)", directoryHint: .isDirectory)

        init() throws {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }

        deinit {
            try? FileManager.default.removeItem(at: url)
        }

        func file(_ name: String, _ data: Data) throws -> URL {
            let file = url.appending(path: name)
            try data.write(to: file)
            return file
        }

        /// A PDF with a page for each of the given texts; a page with no text has only a drawn box on it, as a
        /// scanned page has only a picture.
        @MainActor
        func pdf(_ name: String, pages: [String]) throws -> URL {
            let bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
            let data = UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
                for page in pages {
                    context.beginPage()
                    UIColor.gray.setFill()
                    context.fill(CGRect(x: 40, y: 600, width: 100, height: 100))
                    (page as NSString).draw(in: bounds.insetBy(dx: 40, dy: 40), withAttributes: [.font: UIFont.systemFont(ofSize: 14)])
                }
            }
            return try file(name, data)
        }
    }

    @Test func `text, Markdown, code, JSON, XML and CSV are read as the text they are`() async throws {
        let folder = try Folder()
        let urls = try [
            folder.file("notes.txt", Data("Four raised beds.\n".utf8)),
            folder.file("plan.md", Data("# Plan\n\n- Dig".utf8)),
            folder.file("main.swift", Data("let beds = 4\n".utf8)),
            folder.file("beds.json", Data(#"{"beds": 4}"#.utf8)),
            folder.file("beds.xml", Data("<beds count=\"4\"/>".utf8)),
            folder.file("beds.csv", Data("bed,crop\nnorth,tomato\n".utf8))
        ]

        let result = await DocumentLoader.load(from: urls)

        #expect(result.refusals.isEmpty)
        #expect(result.documents.map(\.name) == ["notes.txt", "plan.md", "main.swift", "beds.json", "beds.xml", "beds.csv"])
        let texts = ["Four raised beds.", "# Plan\n\n- Dig", "let beds = 4", #"{"beds": 4}"#, "<beds count=\"4\"/>", "bed,crop\nnorth,tomato"]
        #expect(result.documents.map(\.text) == texts)
    }

    @Test func `a file from Windows is taken in with its lines ending as everywhere else, and measured so`() async throws {
        let folder = try Folder()
        let url = try folder.file("windows.txt", Data("Four raised beds.\r\nSandy loam.\r\n\r\nNorth bed: tomatoes.\r\n".utf8))

        let result = await DocumentLoader.load(from: [url])

        let text = "Four raised beds.\nSandy loam.\n\nNorth bed: tomatoes."
        #expect(result.documents.map(\.text) == [text])
        #expect(result.records.map(\.characterCount) == [text.count])
        #expect(result.records.first?.fingerprint == ProjectDocument(describing: AttachedDocument(name: "unix.txt", text: text)).fingerprint)
    }

    @Test func `a web page is read as its words, and rich text as its text`() async throws {
        let folder = try Folder()
        let page = "<html><head><title>Beds</title><style>p { color: red }</style></head><body><h1>Beds</h1><p>Four <b>raised</b> beds.</p></body></html>"
        let rich = #"{\rtf1\ansi\deff0 {\fonttbl {\f0 Helvetica;}}\f0\fs24 Four {\b raised} beds.}"#
        let urls = try [folder.file("beds.html", Data(page.utf8)), folder.file("beds.rtf", Data(rich.utf8))]

        let result = await DocumentLoader.load(from: urls)

        #expect(result.refusals.isEmpty)
        let web = try #require(result.documents.first?.text)
        #expect(web.contains("Four raised beds.") && !web.contains("<") && !web.contains("color"))
        #expect(result.documents.last?.text == "Four raised beds.")
    }

    @Test func `a PDF is read page by page, so that its passages know their pages`() async throws {
        let folder = try Folder()
        let url = try await folder.pdf("book.pdf", pages: ["Slugs ate the lettuce.", "", "The shed is green."])

        let result = await DocumentLoader.load(from: [url])

        let book = try #require(result.documents.first)
        #expect(result.refusals.isEmpty)
        #expect(DocumentPages.pageCount(of: book.text) == 3)
        let pages = book.text.split(separator: DocumentPages.pageEnd, omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        #expect(pages == ["Slugs ate the lettuce.", "", "The shed is green.", ""])
        #expect(ProjectDocument(describing: book).pageCount == 3)
        #expect(DocumentPassage.all(of: book).map(\.page) == [1])
    }

    @Test func `a scanned PDF, a file that is not text, an empty file and a missing one are refused, each with its reason`() async throws {
        let folder = try Folder()
        let urls = try [
            await folder.pdf("scan.pdf", pages: ["", ""]),
            folder.file("photo.png", Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D])),
            folder.file("blank.txt", Data(" \n".utf8)),
            folder.url.appending(path: "gone.txt"),
            folder.file("broken.pdf", Data("not a pdf at all".utf8)),
            folder.file("notes.txt", Data("Kept.".utf8))
        ]

        let result = await DocumentLoader.load(from: urls)

        #expect(result.refusals == [
            FileRefusal(name: "scan.pdf", kind: .scanned),
            FileRefusal(name: "photo.png", kind: .notText),
            FileRefusal(name: "blank.txt", kind: .empty),
            FileRefusal(name: "gone.txt", kind: .unreadable),
            FileRefusal(name: "broken.pdf", kind: .unreadable)
        ])
        #expect(result.documents.map(\.name) == ["notes.txt"])
        #expect(await DocumentLoader.documents(from: urls).map(\.name) == ["notes.txt"])
    }

    @Test func `a file over the cap is refused as too long`() async throws {
        let folder = try Folder()
        let url = try folder.file("huge.txt", Data(String(repeating: "a", count: FileTextReader.maximumLength + 1).utf8))

        let result = await DocumentLoader.load(from: [url])

        #expect(result.refusals == [FileRefusal(name: "huge.txt", kind: .tooLong)])
    }
}
