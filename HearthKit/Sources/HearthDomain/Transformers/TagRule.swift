import Foundation
import HearthCore

/// One tag in use, and how many chats carry it.
public struct TagCount: Hashable, Sendable, Identifiable {
    /// The tag as it is shown.
    public let name: String
    /// How many chats carry it, whatever case each spells it in.
    public let count: Int

    /// What tells one tag from another: the tag without its case.
    public var id: String { TagRule.key(name) }

    public init(name: String, count: Int) {
        self.name = name
        self.count = count
    }
}

/// What a tag on a chat may be, and how the tags of a chat are added to, taken from and counted.
///
/// A tag is a short label the user makes up: one line without commas, at most `maximumLength` Unicode scalars,
/// with no `#` or space before it and nothing unseen inside it. Two tags are the same whatever their case, though
/// not whatever their accents, and a tag is shown as it was first typed. A chat carries at most `maximumCount`, in
/// the order they were added. There is no list of tags beside the chats: a tag exists for as long as some chat
/// carries it.
///
/// Every step is said in Unicode scalars and their properties, never in a language's own idea of a letter or an
/// order, so that the Android app can do the same: `Spec/vectors/tag_rule.json` holds both to it.
public enum TagRule {
    /// The most Unicode scalars a tag may hold; the whole characters that fit are kept and the rest cut off.
    public static let maximumLength = 24
    /// The most tags one chat may carry.
    public static let maximumCount = 8

    /// What two tags are compared by: each scalar of the tag replaced by its lowercase where that is one scalar,
    /// and left as it is where it is not (only U+0130, capital I with a dot), and the whole composed again (NFC),
    /// since lowering a letter can leave it beside an accent it now has a composed form with. No scalar is looked
    /// at with its neighbours, so a sigma at the end of a word is the same sigma as anywhere else. Accents count.
    public static func key(_ tag: String) -> String {
        var key = String.UnicodeScalarView()
        var isPlain = true
        for scalar in tag.unicodeScalars {
            key.append(lowercase(scalar))
            isPlain = isPlain && scalar.isASCII
        }
        return isPlain ? String(key) : String(key).precomposedStringWithCanonicalMapping
    }

    /// Whether a scalar ends a tag as it is typed: a comma or a line break (LF, CR, U+2028, U+2029).
    public static func isSeparator(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "," || scalar == "\n" || scalar == "\r" || scalar == "\u{2028}" || scalar == "\u{2029}"
    }

    /// What is typed into a field of tags, parted where the last tag typed ends: everything before the last comma
    /// or line break, which is finished and can be added, and what follows it, which is still being typed.
    /// `nil` while nothing typed ends a tag.
    public static func finished(in typed: String) -> (finished: String, rest: String)? {
        let scalars = typed.unicodeScalars
        guard let end = scalars.lastIndex(where: isSeparator) else {
            return nil
        }
        return (String(scalars[..<end]), String(scalars[scalars.index(after: end)...]))
    }

    /// The tags in what was typed, in order: the text is cut at each comma and line break, and each part is made
    /// a tag as `tag(from:)` has it. A part with nothing left is no tag, and of two that are the same the first
    /// is kept.
    public static func tags(in text: String) -> [String] {
        distinct(text.unicodeScalars.split(whereSeparator: isSeparator).compactMap(tag(from:)))
    }

    /// The tags of a chat as they may stand, whatever was read from a file or from another device: each made to
    /// the rule, none twice, and no more than `maximumCount`.
    public static func cleaned(_ tags: [String]) -> [String] {
        // Most chats carry none, and are passed straight through.
        tags.isEmpty ? tags : Array(distinct(tags.flatMap { Self.tags(in: $0) }).prefix(maximumCount))
    }

    /// A chat's tags with those typed added at the end. A tag the chat already carries is not added again, and one
    /// that some chat already carries is spelled as it is there. Nothing is added beyond `maximumCount`.
    ///
    /// - Parameter inUse: Every tag some chat carries, as it is shown.
    public static func adding(_ text: String, to tags: [String], inUse: [String]) -> [String] {
        let spelled = Self.tags(in: text).map { typed in inUse.first { key($0) == key(typed) } ?? typed }
        return Array(distinct(tags + spelled).prefix(maximumCount))
    }

    /// A chat's tags without the given one, whatever its case.
    public static func removing(_ tag: String, from tags: [String]) -> [String] {
        tags.filter { key($0) != key(tag) }
    }

    /// Whether the given tag is among a chat's, whatever its case.
    public static func holds(_ tag: String, in tags: [String]) -> Bool {
        tags.contains { key($0) == key(tag) }
    }

    /// Every tag in use among the chats whose tags are given, each with the number of chats that carry it, in the
    /// order of their keys read scalar by scalar: the same order on every device, whatever its language. Where
    /// chats spell a tag in different cases, as two devices may before they sync, it is shown in the spelling
    /// that comes first read the same way.
    public static func counts(in lists: [[String]]) -> [TagCount] {
        var spellings: [String: String] = [:]
        var totals: [String: Int] = [:]
        for tag in lists.joined() {
            let key = key(tag)
            spellings[key] = spellings[key].map { isOrdered(tag, before: $0) ? tag : $0 } ?? tag
            totals[key, default: 0] += 1
        }
        return totals.keys
            .sorted(by: isOrdered)
            .map { TagCount(name: spellings[$0] ?? $0, count: totals[$0] ?? 0) }
    }

    /// Whether one text comes before another, comparing their Unicode scalars one by one by their numbers: not
    /// as a language orders words, and not by UTF-16 units, which put some scalars elsewhere.
    public static func isOrdered(_ first: String, before second: String) -> Bool {
        first.unicodeScalars.lexicographicallyPrecedes(second.unicodeScalars)
    }
}

// How one tag is made of a part of what was typed.
private extension TagRule {
    /// One tag from a part of what was typed that holds no comma or line break; `nil` when nothing is left of it.
    ///
    /// In order: every control and format scalar (general category Cc or Cf) is taken out, save those that are
    /// white space and the two joiners U+200C and U+200D, which emoji and some scripts need; the letters are
    /// composed (NFC); each run of white space becomes one space and those at the ends go; every `#` and white
    /// space before the tag is dropped; the whole characters that fit `maximumLength` scalars are kept; and the
    /// white space the cut left at the end goes. Doing all of it again to a tag changes nothing.
    static func tag(from part: Substring.UnicodeScalarView) -> String? {
        var seen = String.UnicodeScalarView()
        seen.append(contentsOf: part.filter { !isUnseen($0) })
        var words = String.UnicodeScalarView()
        var isAfterSpace = true
        // Leading white space is never taken, and a run inside is taken once, as a space.
        for scalar in String(seen).precomposedStringWithCanonicalMapping.unicodeScalars {
            let isSpace = scalar.properties.isWhitespace
            if !isSpace || !isAfterSpace {
                words.append(isSpace ? " " : scalar)
            }
            isAfterSpace = isSpace
        }
        let named = String(String.UnicodeScalarView(words.drop { $0 == "#" || $0 == " " }))
        var kept = String.UnicodeScalarView()
        for character in named {
            guard kept.count + character.unicodeScalars.count <= maximumLength else {
                break
            }
            kept.append(contentsOf: character.unicodeScalars)
        }
        while kept.last == " " {
            kept.removeLast()
        }
        return kept.isEmpty ? nil : String(kept)
    }

    /// Whether a scalar is one a tag never holds: a control or a format scalar, such as NUL or one that turns the
    /// writing round. White space among the controls is kept, to be made a space, and so are the two joiners.
    static func isUnseen(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.isASCII {
            return (scalar.value < 0x20 || scalar.value == 0x7F) && !scalar.properties.isWhitespace
        }
        guard scalar != "\u{200C}", scalar != "\u{200D}", !scalar.properties.isWhitespace else {
            return false
        }
        let category = scalar.properties.generalCategory
        return category == .control || category == .format
    }

    /// A scalar's lowercase where that is one scalar; the scalar itself where it has none or it is several.
    static func lowercase(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        if scalar.isASCII {
            return ("A"..."Z").contains(scalar) ? Unicode.Scalar(UInt8(scalar.value) + 0x20) : scalar
        }
        let lowered = scalar.properties.lowercaseMapping.unicodeScalars
        guard let first = lowered.first, lowered.count == 1 else {
            return scalar
        }
        return first
    }

    /// The tags given, each once: of two that are the same the first is kept.
    static func distinct(_ tags: [String]) -> [String] {
        var seen: Set<String> = []
        return tags.filter { seen.insert(key($0)).inserted }
    }
}
