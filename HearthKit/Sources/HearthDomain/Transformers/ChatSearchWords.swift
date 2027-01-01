import Foundation

/// Cuts text into the words a search across chats goes by, the same way for what is typed and for what is searched.
///
/// A word is a run of letters and digits, compared without regard to case, accents or width, so `Cafe` finds
/// `café`. Chinese and Japanese are written without spaces, so there each character is a word of its own.
enum ChatSearchWords {
    /// The text as it is compared: without case, accents or width, and with each letter written one way.
    static func folded(_ text: some StringProtocol) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).precomposedStringWithCanonicalMapping
    }

    /// The words of a text as it is compared, in order, repeats included.
    static func words(in text: some StringProtocol) -> [String] {
        let folded = folded(text)
        return ranges(in: folded).map { String(folded.unicodeScalars[$0]) }
    }

    /// How a text is compared with what was typed when it is searched for as it stands, not word by word.
    static let folding: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

    /// The words a search goes by: those typed, each once and in the order typed, and no more than `limit` of them.
    /// A single plain letter or digit is left out when anything else was typed, as the letter a word is begun
    /// with, or the `s` after an apostrophe, says nothing. Of the rest the commonest words are left out, unless
    /// they are all there is.
    static func terms(of query: String, limit: Int) -> [String] {
        var seen: Set<String> = []
        let typed = words(in: query).filter { seen.insert($0).inserted }
        let whole = typed.filter { !($0.unicodeScalars.count == 1 && $0.unicodeScalars.allSatisfy(\.isASCII)) }
        let telling = whole.filter { !PassageFinder.commonWords.contains($0) }
        return Array((telling.isEmpty ? (whole.isEmpty ? typed : whole) : telling).prefix(limit))
    }

    /// The runs of two or more characters of Chinese or Japanese in what was typed, as they are compared. Each is
    /// a word or a phrase, which a chat must hold whole to be found: its characters apart would be other words.
    static func unspacedRuns(in query: String) -> [String] {
        var runs: [String] = []
        var run = String.UnicodeScalarView()
        // A space after the last character ends a run that the text ends with.
        for scalar in Array(folded(query).unicodeScalars) + [" "] {
            if kind(of: scalar) == .alone {
                run.append(scalar)
                continue
            }
            if run.count > 1 {
                runs.append(String(run))
            }
            run.removeAll()
        }
        return runs
    }

    /// Whether a word of a text answers a word of the search: it begins with it, so that a search finds a word
    /// while it is still being typed. A search word of one character must be the whole word.
    static func matches(_ word: String, term: String) -> Bool {
        isWhole(term) ? word == term : word.unicodeScalars.starts(with: term.unicodeScalars)
    }

    /// Whether a search word is matched only by itself, as a single character is.
    static func isWhole(_ term: String) -> Bool {
        term.unicodeScalars.count == 1
    }

    /// Where the words stand in a text, in order. A word begins at a letter or a digit and runs on through the
    /// letters, digits and accents that follow it.
    static func ranges(in text: String) -> [Range<String.Index>] {
        let scalars = text.unicodeScalars
        var ranges: [Range<String.Index>] = []
        var start: String.Index?
        var index = scalars.startIndex
        while index != scalars.endIndex {
            let kind = kind(of: scalars[index])
            if kind != .mark, let begun = start, kind != .letter {
                ranges.append(begun..<index)
                start = nil
            }
            let next = scalars.index(after: index)
            if kind == .letter {
                start = start ?? index
            } else if kind == .alone {
                ranges.append(index..<next)
            }
            index = next
        }
        if let start {
            ranges.append(start..<scalars.endIndex)
        }
        return ranges
    }

    /// What a character is to a word.
    private enum ScalarKind {
        /// A letter or a digit, which begins a word or carries one on.
        case letter
        /// An accent, which carries a word on but begins none.
        case mark
        /// A character that is a word by itself.
        case alone
        /// Anything else, which ends a word.
        case other
    }

    /// Unicode's kinds of letter and digit.
    private static let letterCategories: Set<Unicode.GeneralCategory> = [
        .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber, .otherNumber
    ]
    /// Unicode's kinds of accent.
    private static let markCategories: Set<Unicode.GeneralCategory> = [.nonspacingMark, .spacingMark, .enclosingMark]
    /// Chinese and Japanese writing, which runs on without spaces: kana, whole and half width, without the marks
    /// that voice the kana before them, and the blocks of Chinese characters.
    private static let unspacedBlocks: [ClosedRange<UInt32>] = [
        0x3040...0x3098, 0x309D...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF66...0xFF9F, 0x20000...0x2FA1F
    ]

    private static func kind(of scalar: Unicode.Scalar) -> ScalarKind {
        // Plain letters and digits, which most text is made of, are told apart without looking anything up.
        if scalar.isASCII {
            return ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || ("A"..."Z").contains(scalar) ? .letter : .other
        }
        if unspacedBlocks.contains(where: { $0.contains(scalar.value) }) {
            return .alone
        }
        let category = scalar.properties.generalCategory
        if letterCategories.contains(category) {
            return .letter
        }
        return markCategories.contains(category) ? .mark : .other
    }
}
