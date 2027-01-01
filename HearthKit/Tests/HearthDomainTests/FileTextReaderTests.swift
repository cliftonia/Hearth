import Foundation
@testable import HearthDomain
import Testing

/// Telling text from what is not text in the bytes of a picked file, and keeping the pages of a text apart.
struct FileTextReaderTests {
    @Test func `plain text is read as it is, in UTF-8 with or without its mark`() {
        #expect(FileTextReader.text(from: Data("Tomatoes — four beds.\n".utf8)) == .success("Tomatoes — four beds.\n"))
        #expect(FileTextReader.text(from: Data([0xEF, 0xBB, 0xBF]) + Data("Beds".utf8)) == .success("Beds"))
    }

    @Test func `UTF-16 is read by its mark, and without one by where its empty bytes fall`() throws {
        let words = "Four raised beds, sandy loam."
        let marked = try #require(words.data(using: .utf16))
        let little = try #require(words.data(using: .utf16LittleEndian))
        let big = try #require(words.data(using: .utf16BigEndian))

        #expect(FileTextReader.text(from: marked) == .success(words))
        #expect(FileTextReader.text(from: little) == .success(words))
        #expect(FileTextReader.text(from: big) == .success(words))
    }

    @Test func `text in an older Western encoding is still read`() {
        // "café" as Windows wrote it: not valid UTF-8, and plainly text.
        #expect(FileTextReader.text(from: Data([0x63, 0x61, 0x66, 0xE9])) == .success("café"))
    }

    @Test func `the five bytes Windows-1252 gives no character are the controls of their own numbers, and the rest of the file stays Windows-1252`() {
        // "price", a euro sign, the five empty bytes, "caf" and an e acute. Foundation refuses these bytes as
        // Windows-1252, and read as Latin-1 the euro sign would be the control U+0080.
        let bytes = Data("price ".utf8) + Data([0x80, 0x81, 0x8D, 0x8F, 0x90, 0x9D]) + Data(" caf".utf8) + Data([0xE9])

        let read = try? FileTextReader.text(from: bytes).get()

        #expect(read?.unicodeScalars.map(\.value) == "price \u{20AC}\u{81}\u{8D}\u{8F}\u{90}\u{9D} caf\u{E9}".unicodeScalars.map(\.value))
    }

    @Test func `every byte Windows-1252 has a character for is read as the system reads it`() {
        let defined = Data((0x00...0xFF).filter { ![0x81, 0x8D, 0x8F, 0x90, 0x9D].contains($0) }.map { UInt8($0) })

        #expect(FileTextReader.windows1252(defined) == String(data: defined, encoding: .windowsCP1252))
        #expect(FileTextReader.windows1252(defined).unicodeScalars.count == 251)
    }

    @Test func `UTF-8 with a stray byte or two in it is still read as UTF-8, and keeps its accents`() {
        // 150 bytes of UTF-8 and one byte that is none: one stray byte in a hundred is allowed.
        let damaged = Data(String(repeating: "café ", count: 25).utf8) + Data([0xFF])
        // The same damage in a text too short to bear it: three stray bytes among 28.
        let wrecked = Data("café ".utf8) + Data([0xFF, 0xFE, 0xFF]) + Data("four raised beds.. ".utf8)

        #expect(FileTextReader.text(from: damaged) == .success(String(repeating: "café ", count: 25) + "\u{FFFD}"))
        #expect(FileTextReader.text(from: wrecked) == .failure(.notText))
        #expect(UTF8Count(of: damaged).sequences == 25 && UTF8Count(of: damaged).strayBytes == 1)
        // A sequence cut short is so many stray bytes; an overlong form and a surrogate are not sequences.
        #expect(UTF8Count(of: Data([0xE2, 0x82, 0x41, 0xC0, 0x80, 0xED, 0xA0, 0x80])).strayBytes == 7)
        #expect(UTF8Count(of: Data([0xE2, 0x82, 0xAC, 0xF0, 0x9F, 0x8C, 0xB1])).sequences == 2)
    }

    @Test func `Cyrillic in its older encoding is not told apart: read as Western nonsense, or refused where two bytes happen to be UTF-8`() {
        // "Привет, мир" in Windows-1251: no two bytes of it make a UTF-8 sequence, so it is taken for Western.
        let greeting = Data([0xCF, 0xF0, 0xE8, 0xE2, 0xE5, 0xF2, 0x2C, 0x20, 0xEC, 0xE8, 0xF0])
        // "Её дом": the first two bytes, 0xC5 0xB8, are a UTF-8 sequence, and the rest is far too much damage.
        let hers = Data([0xC5, 0xB8, 0x20, 0xE4, 0xEE, 0xEC])

        #expect(FileTextReader.text(from: greeting) == .success("Ïðèâåò, ìèð"))
        #expect(FileTextReader.text(from: hers) == .failure(.notText))
    }

    @Test func `line endings from Windows and from an old Mac become line feeds as a file is taken in`() {
        #expect(FileTextReader.normalisingLineEnds("one\r\ntwo\rthree\nfour\r\r\nfive\r") == "one\ntwo\nthree\nfour\n\nfive\n")
        #expect(FileTextReader.normalisingLineEnds("Beds — née\r\n") == "Beds — née\n")
        #expect(FileTextReader.checked("\r\nFour beds.\r\nSandy loam.\r\n") == .success("Four beds.\nSandy loam."))
        #expect(FileTextReader.checked("Page one.\r\n\u{0C}", keepsEnd: true) == .success("Page one.\n\u{0C}"))
        #expect(FileTextReader.checked("\r\n\r") == .failure(.empty))
    }

    @Test func `pages are asked for no further than the one that makes them too long together`() {
        var asked = 0
        let page = String(repeating: "a", count: 10_000)

        let long = FileTextReader.pageTexts(count: 1_000) { _ in
            asked += 1
            return page
        }

        #expect(long == .failure(.tooLong))
        // Five hundred pages are exactly five million characters, which a file may hold; the next is one too many.
        #expect(asked == 501)
        #expect(FileTextReader.pageTexts(count: 500) { _ in page } == .success(Array(repeating: page, count: 500)))
    }

    @Test func `bytes that are not text are refused, not read as nonsense`() {
        let picture = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52])
        let archive = Data("PK".utf8) + Data([0x03, 0x04, 0x14, 0x00, 0x06, 0x00]) + Data((0..<200).map { UInt8($0 % 32) })
        let noisy = Data("Words ".utf8) + Data([UInt8](repeating: 0x01, count: 40))

        #expect(FileTextReader.text(from: picture) == .failure(.notText))
        #expect(FileTextReader.text(from: archive) == .failure(.notText))
        #expect(FileTextReader.text(from: noisy) == .failure(.notText))
    }

    @Test func `a text with nothing in it is refused, and one within the cap is trimmed and kept`() {
        #expect(FileTextReader.checked(" \n\t ") == .failure(.empty))
        #expect(FileTextReader.checked("  Beds.\n") == .success("Beds."))
    }

    @Test func `a text over five million characters is refused, and one of exactly that is kept`() {
        let most = String(repeating: "a", count: FileTextReader.maximumLength)

        #expect(FileTextReader.maximumLength == 5_000_000)
        #expect(FileTextReader.checked(most) == .success(most))
        #expect(FileTextReader.checked(most + "a") == .failure(.tooLong))
    }

    // MARK: Pages

    @Test func `pages are kept apart in one text, an empty page counted, and a text without pages has none`() {
        let text = DocumentPages.text(ofPages: [" One.\n", "", "Three\u{0C}."])

        #expect(text == "One.\u{0C}\n\u{0C}\nThree.\u{0C}")
        #expect(DocumentPages.pageCount(of: text) == 3)
        #expect(DocumentPages.pageCount(of: "No pages here.") == nil)
        #expect(FileTextReader.checked(text, keepsEnd: true) == .success(text))
    }

    @Test func `each passage of a paged file knows the page it begins on`() {
        // Three pages of two passages each: a passage is a line as long as a passage.
        let line = String(repeating: "word ", count: 239) + "end."
        let page = line + "\n" + line
        let file = AttachedDocument(name: "book.pdf", text: DocumentPages.text(ofPages: [page, page, page]))

        let passages = DocumentPassage.all(of: file)

        #expect(passages.map(\.ordinal) == Array(1...passages.count))
        #expect(passages.map(\.page).first == 1)
        #expect(passages.map(\.page).last == 3)
        #expect(Set(passages.compactMap(\.page)) == [1, 2, 3])
        #expect(passages.compactMap(\.page) == passages.compactMap(\.page).sorted())
        #expect(passages.map(\.text).joined() == file.text)
        #expect(ProjectDocument(describing: file).pageCount == 3)
    }

    @Test func `the passages of a file without pages know only their place`() {
        let file = AttachedDocument(name: "notes.txt", text: String(repeating: "A line of notes.\n", count: 200))

        let passages = DocumentPassage.all(of: file)

        #expect(passages.count > 1)
        #expect(passages.allSatisfy { $0.page == nil })
        #expect(ProjectDocument(describing: file).pageCount == nil)
    }
}
