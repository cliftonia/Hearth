import Foundation

/// Why a file that was picked is not taken in.
public enum FileRefusalKind: Error, Sendable, Hashable {
    /// The file could not be opened or made sense of.
    case unreadable
    /// The file is not text: a picture, an archive, a program.
    case notText
    /// A PDF of pictures of pages, with no text in it to read.
    case scanned
    /// The file holds nothing but blank space.
    case empty
    /// The text is longer than a file may be.
    case tooLong
}

/// Reads the bytes of a file as text, and refuses bytes that are not text rather than making nonsense of them.
///
/// Pure, so that every rule of it is tested without a file: which encoding the bytes are in, what counts as not
/// being text at all, and how long a text may be.
public enum FileTextReader {
    /// The most characters of text one file may hold.
    public static let maximumLength = 5_000_000
    /// The largest share of a file's bytes that may be control characters before it is taken for something other
    /// than text: one in ten.
    static let largestControlShare = 0.1
    /// How many bytes a text read as UTF-8 must have for each of its bytes that is not UTF-8: a hundred, so that
    /// at most one byte in a hundred may be out of place.
    static let bytesPerStrayByte = 100

    /// The text the bytes of a file hold.
    ///
    /// Bytes that begin with a byte-order mark are read in the encoding it names. Bytes without one are refused
    /// if they hold a NUL or are mostly control characters, unless the NULs lie as they do in UTF-16 without a
    /// mark, which is then what they are read as. What is left is read as UTF-8. Where it is not wholly UTF-8,
    /// the bytes that belong to no UTF-8 sequence are counted, and the sequences of more than one byte: with any
    /// such sequence and no more than one stray byte in a hundred it is UTF-8 with a little damage, and each stray
    /// byte is read as U+FFFD; with no such sequence at all it is Windows-1252, the usual encoding of an older
    /// text file, read by the app's own table (`windows1252`); anything else is refused. An older encoding other than the Western
    /// one, Cyrillic Windows-1251 say, is not told apart: with no pair of bytes that happens to be UTF-8 it is
    /// read as Western and comes out as nonsense, and with one it is refused.
    public static func text(from data: Data) -> Result<String, FileRefusalKind> {
        if let marked = markedText(from: data) {
            return marked
        }
        if let encoding = unmarkedUTF16(data) {
            return String(data: data, encoding: encoding).map(Result.success) ?? .failure(.notText)
        }
        guard !isBinary(data) else {
            return .failure(.notText)
        }
        if let text = String(data: data, encoding: .utf8) {
            return .success(text)
        }
        let count = UTF8Count(of: data)
        if count.sequences > 0 {
            return count.strayBytes * bytesPerStrayByte <= data.count ? .success(String(decoding: data, as: UTF8.self)) : .failure(.notText)
        }
        return .success(windows1252(data))
    }

    /// What the bytes from 0x80 to 0x9F are in Windows-1252, as UTF-16 units; every other byte is the character
    /// of its own number. The five that Windows-1252 gives no character (0x81, 0x8D, 0x8F, 0x90, 0x9D) are the
    /// control characters of their own numbers, as Windows itself and the web read them.
    private static let windows1252High: [UInt16] = [
        0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F,
        0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178
    ]

    /// Bytes read as Windows-1252, every one of them: no byte is refused.
    ///
    /// It is spelled out here, not left to the system, because decoders differ over the five bytes the encoding
    /// leaves empty: Foundation refuses a text that holds one, and reading the whole file as Latin-1 instead
    /// would turn its curly quotes and euro signs into controls. The Android app reads by the same table, so
    /// the same file is the same text, and has the same fingerprint, on both.
    static func windows1252(_ data: Data) -> String {
        String(decoding: data.map { (0x80...0x9F).contains($0) ? windows1252High[Int($0) - 0x80] : UInt16($0) }, as: UTF16.self)
    }

    /// A text with every line ending as a line feed: each carriage return and line feed together becomes one
    /// line feed, and then each carriage return left on its own does. A file from Windows would otherwise be
    /// one endless line to whatever cuts it by its lines.
    public static func normalisingLineEnds(_ text: String) -> String {
        let carriageReturn = UInt8(ascii: "\r")
        let lineFeed = UInt8(ascii: "\n")
        guard text.utf8.contains(carriageReturn) else {
            return text
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(text.utf8.count)
        var followsCarriageReturn = false
        for byte in text.utf8 {
            if byte == carriageReturn {
                bytes.append(lineFeed)
            } else if byte != lineFeed || !followsCarriageReturn {
                bytes.append(byte)
            }
            followsCarriageReturn = byte == carriageReturn
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// The texts of a file's pages, asked for one at a time and no further than the page at which they are
    /// together longer than a file may be, which is then refused: a PDF of a hundred thousand pages is not read
    /// to its end to be told it is too long.
    ///
    /// - Parameters:
    ///   - count: How many pages the file has.
    ///   - page: The text of the page at an index, counting from zero.
    public static func pageTexts(count: Int, page: (Int) -> String) -> Result<[String], FileRefusalKind> {
        var pages: [String] = []
        var length = 0
        for index in 0..<count {
            let text = page(index)
            length += text.count
            guard length <= maximumLength else {
                return .failure(.tooLong)
            }
            pages.append(text)
        }
        return .success(pages)
    }

    /// A text as a file's: its line endings made line feeds (`normalisingLineEnds`), then trimmed of the blank
    /// space around it, and refused when nothing is left or it is longer than a file may be. Every file taken in
    /// passes through here, so what is measured, fingerprinted and kept never holds a carriage return.
    ///
    /// - Parameter keepsEnd: Whether what ends the text is kept, as for a text of pages, whose last page's end
    ///   would otherwise be trimmed away with the blank space.
    public static func checked(_ text: String, keepsEnd: Bool = false) -> Result<String, FileRefusalKind> {
        let text = normalisingLineEnds(text)
        let trimmed = keepsEnd ? text : text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains(where: { !$0.isWhitespace }) else {
            return .failure(.empty)
        }
        return trimmed.count > maximumLength ? .failure(.tooLong) : .success(trimmed)
    }

    /// The text of bytes that begin with a byte-order mark, without the mark; `nil` for bytes that have none. Bytes
    /// whose mark names an encoding they are not in are refused.
    private static func markedText(from data: Data) -> Result<String, FileRefusalKind>? {
        let marks: [(bytes: [UInt8], encoding: String.Encoding)] = [
            ([0xEF, 0xBB, 0xBF], .utf8),
            ([0xFF, 0xFE, 0x00, 0x00], .utf32LittleEndian),
            ([0x00, 0x00, 0xFE, 0xFF], .utf32BigEndian),
            ([0xFF, 0xFE], .utf16LittleEndian),
            ([0xFE, 0xFF], .utf16BigEndian)
        ]
        guard let mark = marks.first(where: { data.starts(with: $0.bytes) }) else {
            return nil
        }
        return String(data: data.dropFirst(mark.bytes.count), encoding: mark.encoding).map(Result.success) ?? .failure(.notText)
    }

    /// The UTF-16 the bytes are in, if they have the look of it without a mark: an even number of bytes, of which
    /// at least four in ten of those in one place of each pair are NUL and none of those in the other.
    private static func unmarkedUTF16(_ data: Data) -> String.Encoding? {
        guard data.count >= 2, data.count.isMultiple(of: 2) else {
            return nil
        }
        var evenNULs = 0
        var oddNULs = 0
        for (place, byte) in data.enumerated() where byte == 0 {
            if place.isMultiple(of: 2) {
                evenNULs += 1
            } else {
                oddNULs += 1
            }
        }
        let needed = Int((Double(data.count / 2) * 0.4).rounded(.up))
        if evenNULs == 0, oddNULs >= needed {
            return .utf16LittleEndian
        }
        return oddNULs == 0 && evenNULs >= needed ? .utf16BigEndian : nil
    }

    /// Whether bytes are something other than text: they hold a NUL, or more than `largestControlShare` of them
    /// are control characters other than the tab, the line breaks and the form feed.
    private static func isBinary(_ data: Data) -> Bool {
        var controls = 0
        for byte in data {
            if byte == 0 {
                return true
            }
            if (byte < 0x20 && ![0x09, 0x0A, 0x0C, 0x0D].contains(byte)) || byte == 0x7F {
                controls += 1
            }
        }
        return Double(controls) > Double(data.count) * largestControlShare
    }
}

/// What bytes that are not wholly UTF-8 hold of it: the sequences of two to four bytes that are well formed, and
/// the bytes that belong to no well-formed sequence. A byte that cannot begin or continue a sequence where it
/// stands is counted on its own, and the count goes on from the byte after it.
struct UTF8Count: Hashable, Sendable {
    /// The well-formed sequences of more than one byte.
    private(set) var sequences = 0
    /// The bytes that are part of no well-formed sequence.
    private(set) var strayBytes = 0

    init(of data: Data) {
        let bytes = [UInt8](data)
        var index = 0
        while index < bytes.count {
            let length = Self.sequenceLength(in: bytes, at: index)
            if length == 0 {
                strayBytes += 1
                index += 1
            } else {
                sequences += length > 1 ? 1 : 0
                index += length
            }
        }
    }

    /// One shape a sequence of more than one byte may have: the bytes that may begin it, those that may come
    /// second, and how many bytes it has. Every byte after the second is 0x80 to 0xBF.
    private struct Form {
        let lead: ClosedRange<UInt8>
        let second: ClosedRange<UInt8>
        let length: Int
    }

    /// The well-formed shapes (the Unicode Standard's table 3-7): overlong forms, surrogates and anything past
    /// U+10FFFF are not among them.
    private static let forms = [
        Form(lead: 0xC2...0xDF, second: 0x80...0xBF, length: 2),
        Form(lead: 0xE0...0xE0, second: 0xA0...0xBF, length: 3),
        Form(lead: 0xE1...0xEC, second: 0x80...0xBF, length: 3),
        Form(lead: 0xED...0xED, second: 0x80...0x9F, length: 3),
        Form(lead: 0xEE...0xEF, second: 0x80...0xBF, length: 3),
        Form(lead: 0xF0...0xF0, second: 0x90...0xBF, length: 4),
        Form(lead: 0xF1...0xF3, second: 0x80...0xBF, length: 4),
        Form(lead: 0xF4...0xF4, second: 0x80...0x8F, length: 4)
    ]

    /// How many bytes the well-formed sequence beginning at an index has, one for a plain ASCII byte; zero when
    /// none begins there.
    private static func sequenceLength(in bytes: [UInt8], at index: Int) -> Int {
        let lead = bytes[index]
        guard lead > 0x7F else {
            return 1
        }
        guard let form = forms.first(where: { $0.lead.contains(lead) }), index + form.length <= bytes.count,
              form.second.contains(bytes[index + 1]),
              bytes[(index + 2)..<(index + form.length)].allSatisfy({ (0x80...0xBF).contains($0) }) else {
            return 0
        }
        return form.length
    }
}
