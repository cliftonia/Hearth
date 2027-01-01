import Foundation
@testable import HearthDomain
import Testing

/// What a tag may be, and how a chat's tags are added to, taken from and counted.
struct TagRuleTests {
    @Test(arguments: [
        ("work", ["work"]),
        ("  Work  ", ["Work"]),
        ("home \t  lab", ["home lab"]),
        ("#recipes", ["recipes"]),
        ("## # recipes", ["recipes"]),
        ("c#", ["c#"]),
        ("", []),
        ("   ", []),
        ("#", []),
        (",,", []),
        ("a, b,c", ["a", "b", "c"]),
        ("first\nsecond\r\nthird", ["first", "second", "third"]),
        ("work, WORK, Work", ["work"]),
        ("café, cafe", ["café", "cafe"]),
        ("abcdefghijklmnopqrstuvwxyz", ["abcdefghijklmnopqrstuvwx"]),
        ("abcdefghijklmnopqrstuvw yz", ["abcdefghijklmnopqrstuvw"]),
        // Seven scalars each: three fit the 24 a tag may hold, and a fourth is not cut in two.
        (String(repeating: "👩‍👩‍👧‍👦", count: 26), [String(repeating: "👩‍👩‍👧‍👦", count: 3)]),
        ("no\u{0}pe", ["nope"]),
        ("abc\u{202E}def", ["abcdef"]),
        ("one\u{2028}two", ["one", "two"]),
        ("ΟΔΟΣ, οδος", ["ΟΔΟΣ", "οδος"])
    ])
    func `what is typed becomes tags: trimmed, on one line, without the hash, cut to length and parted at commas`(typed: String, tags: [String]) {
        #expect(TagRule.tags(in: typed) == tags)
        // A tag that already stands to the rule is left as it is.
        #expect(TagRule.cleaned(tags) == tags)
    }

    @Test func `a tag some chat already carries is added in that chat's spelling, and one the chat has is not added again`() {
        #expect(TagRule.adding("WORK", to: ["garden"], inUse: ["garden", "Work"]) == ["garden", "Work"])
        #expect(TagRule.adding("Garden", to: ["garden"], inUse: ["garden", "Work"]) == ["garden"])
        #expect(TagRule.adding("new, Other", to: ["garden"], inUse: ["garden"]) == ["garden", "new", "Other"])
        #expect(TagRule.adding("Café", to: [], inUse: ["cafe"]) == ["Café"])
    }

    @Test func `a chat carries at most eight tags, in the order they were added`() {
        let seven = (1...7).map { "tag\($0)" }

        let full = TagRule.adding("eighth, ninth", to: seven, inUse: [])

        #expect(full == seven + ["eighth"])
        #expect(TagRule.adding("tenth", to: full, inUse: []) == full)
        #expect(TagRule.cleaned((1...12).map { "t\($0)" }).count == TagRule.maximumCount)
    }

    @Test func `a tag is taken away and looked for whatever its case`() {
        #expect(TagRule.removing("WORK", from: ["garden", "Work"]) == ["garden"])
        #expect(TagRule.removing("boat", from: ["garden"]) == ["garden"])
        #expect(TagRule.holds("GARDEN", in: ["garden"]))
        #expect(!TagRule.holds("gärden", in: ["garden"]))
    }

    @Test func `tags read from elsewhere are made to the rule: parted, none twice, no more than eight`() {
        #expect(TagRule.cleaned(["  #One ", "one", "two,three", "", "\n"]) == ["One", "two", "three"])
        #expect(TagRule.cleaned([]).isEmpty)
    }

    @Test func `the tags in use are listed in alphabetical order whatever the case, each with its chats counted`() {
        let counts = TagRule.counts(in: [["work", "Garden"], ["garden"], [], ["Work", "boat"], ["work"]])

        #expect(counts.map(\.name) == ["boat", "Garden", "Work"])
        #expect(counts.map(\.count) == [1, 2, 3])
        #expect(counts.map(\.id) == ["boat", "garden", "work"])
        #expect(TagRule.counts(in: [[], []]).isEmpty)
    }

    @Test func `what is typed is parted at the last comma or line break: what is finished, and what is still being typed`() throws {
        #expect(TagRule.finished(in: "#Poetry") == nil)
        #expect(TagRule.finished(in: "") == nil)

        let typed = try #require(TagRule.finished(in: "#Poetry, dri"))
        #expect(typed.finished == "#Poetry" && typed.rest == " dri")

        let pasted = try #require(TagRule.finished(in: "a,b\nc,"))
        #expect(pasted.finished == "a,b\nc" && pasted.rest.isEmpty)
        // A line break that is CR LF ends a tag too, and leaves nothing of itself behind.
        #expect(TagRule.finished(in: "a\r\nb")?.rest == "b")
    }

    @Test func `the key lowers each letter alone and leaves accents, and texts are ordered scalar by scalar`() {
        #expect(TagRule.key("ΟΔΟΣ") == "οδοσ")
        #expect(TagRule.key("İ") == "İ")
        #expect(TagRule.key("Æble") == "æble")
        #expect(TagRule.isOrdered("Z", before: "a"))
        #expect(TagRule.isOrdered("ab", before: "abc"))
        #expect(TagRule.isOrdered("\u{FF41}", before: "😀"))
    }
}
