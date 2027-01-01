import Foundation
@testable import HearthDomain
import Testing

/// Which saved prompts the composer offers for what is being written.
struct PromptMatcherTests {
    private static let prompts = [
        SavedPrompt(name: "Summarise", text: "Summarise this in three points."),
        SavedPrompt(name: "Code review", text: "Review this code for bugs."),
        SavedPrompt(name: "Translate", text: "Translate this into French.")
    ]

    private func names(for draft: String) -> [String] {
        PromptMatcher().matches(for: draft, in: Self.prompts).map(\.name)
    }

    @Test func `a slash alone offers every prompt, in the order they are kept`() {
        #expect(names(for: "/") == ["Summarise", "Code review", "Translate"])
    }

    @Test func `what follows the slash is looked for anywhere in a name, whatever its case`() {
        #expect(names(for: "/SUM") == ["Summarise"])
        #expect(names(for: "/re") == ["Code review"])
        #expect(names(for: "/a") == ["Summarise", "Translate"])
    }

    @Test(arguments: ["", "sum", "hello /sum", " /sum", "/sum ", "/code review", "/sum\n", "/nothing"])
    func `a draft that is not a slash and part of a name offers nothing`(draft: String) {
        #expect(names(for: draft).isEmpty)
    }
}

/// The blanks of a saved prompt: which are asked for, and how the text reads once they are filled.
struct PromptBlanksTests {
    private static let builtIns = PromptBlanks.BuiltIns(date: "30 December 2026", time: "14:05", clipboard: "copied words")

    private func filled(_ text: String, with values: [String: String] = [:]) -> String {
        PromptBlanks().filling(text, with: values, builtIns: Self.builtIns)
    }

    @Test func `text with no blanks asks for nothing and is left as it is`() {
        let text = "Summarise this in three points."
        #expect(PromptBlanks().names(in: text).isEmpty)
        #expect(filled(text) == text)
    }

    @Test func `a blank used again, in whatever case, is asked for once and filled everywhere`() {
        let text = "Compare {{ Topic }} with {{other-thing}}, then explain {{topic}} to {{TOPIC}} fans."
        #expect(PromptBlanks().names(in: text) == ["Topic", "other-thing"])
        #expect(filled(text, with: ["topic": "tea", "Other-Thing": "coffee"]) == "Compare tea with coffee, then explain tea to tea fans.")
    }

    @Test func `the date, time and clipboard are filled in and never asked for`() {
        let text = "On {{date}} at {{ Time }}: {{CLIPBOARD}} for {{audience}}"
        #expect(PromptBlanks().names(in: text) == ["audience"])
        #expect(filled(text, with: ["date": "never", "audience": "children"]) == "On 30 December 2026 at 14:05: copied words for children")
    }

    @Test func `the clipboard is wanted only by text that has its blank`() {
        #expect(PromptBlanks().usesClipboard(in: "Tidy this: {{ Clipboard }}"))
        #expect(!PromptBlanks().usesClipboard(in: "Tidy the clipboard on {{date}}"))
    }

    @Test func `a moment is written as the locale writes it`() {
        let builtIns = PromptBlanks.BuiltIns(
            now: Date(timeIntervalSince1970: 1_798_639_500),
            clipboard: "",
            locale: Locale(identifier: "en_GB"),
            timeZone: TimeZone(secondsFromGMT: 0) ?? .gmt
        )
        #expect(builtIns.date == "30 December 2026")
        #expect(builtIns.time == "14:05")
    }

    @Test func `a blank with no value is filled with nothing`() {
        #expect(filled("Write to {{name}}.") == "Write to .")
    }

    @Test(arguments: ["{{}}", "{{   }}", "{{ a{b }}", "{{name", "{name}", "{{a.b}}", "{{two\nlines}}"])
    func `braces that hold no name are plain text`(text: String) {
        #expect(PromptBlanks().names(in: text).isEmpty)
        #expect(filled(text, with: ["name": "x", "a": "x", "b": "x"]) == text)
    }

    @Test func `a name is a blank up to its longest length and plain text beyond it`() {
        let longest = String(repeating: "n", count: PromptBlanks.maximumNameLength)
        #expect(PromptBlanks().names(in: "{{\(longest)}}") == [longest])
        #expect(filled("{{\(longest)n}}") == "{{\(longest)n}}")
    }

    @Test func `a value that holds a blank of its own is written as it is`() {
        #expect(filled("{{first}} {{second}}", with: ["first": "{{second}}", "second": "{{date}}"]) == "{{second}} {{date}}")
    }
}

/// What may be kept as a saved prompt, how the list reaches the disk, and what happens when it cannot.
@MainActor
struct PromptStoreTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeTestSubject(holding stored: [SavedPrompt] = [], saved: Recorder<[SavedPrompt]> = Recorder()) async throws -> PromptStore {
        let subject = PromptStore(provider: PromptDataProvider(load: { stored }, save: { saved.record($0) }), clock: { Self.now })
        try await subject.load()
        return subject
    }

    @Test func `a prompt is kept trimmed, with its name on one line, at the top of the list and on disk`() async throws {
        let saved = Recorder<[SavedPrompt]>()
        let subject = try await makeTestSubject(holding: [SavedPrompt(name: "Translate", text: "Translate this.")], saved: saved)

        let kept = try await subject.save(name: "  Code\nreview ", text: "\nReview this code.\n\nBe brief.\n")

        #expect(kept.name == "Code review")
        #expect(kept.text == "Review this code.\n\nBe brief.")
        #expect(kept.updatedAt == Self.now)
        #expect(subject.prompts.map(\.name) == ["Code review", "Translate"])
        #expect(saved.values.last == subject.prompts)
    }

    @Test func `a changed prompt keeps its identifier and moves to the top`() async throws {
        let old = SavedPrompt(name: "Summarise", text: "Summarise this.", updatedAt: Date(timeIntervalSince1970: 1))
        let newer = SavedPrompt(name: "Translate", text: "Translate this.", updatedAt: Date(timeIntervalSince1970: 2))
        let subject = try await makeTestSubject(holding: [old, newer])

        // Its own name, in another case, is not taken for another prompt's.
        try await subject.save(name: "SUMMARISE", text: "Summarise this in three points.", as: old.id)

        #expect(subject.prompts.map(\.id) == [old.id, newer.id])
        #expect(subject.prompts.first?.text == "Summarise this in three points.")
    }

    @Test func `a prompt outside the limits is refused and nothing is written`() async throws {
        let saved = Recorder<[SavedPrompt]>()
        let subject = try await makeTestSubject(holding: [SavedPrompt(name: "Summarise", text: "Summarise this.")], saved: saved)
        let longName = String(repeating: "n", count: PromptRules.maximumNameLength + 1)
        let longText = String(repeating: "t", count: PromptRules.maximumTextLength + 1)

        await #expect(throws: PromptRefusalKind.emptyName) { try await subject.save(name: " \n", text: "Text") }
        await #expect(throws: PromptRefusalKind.nameTooLong) { try await subject.save(name: longName, text: "Text") }
        await #expect(throws: PromptRefusalKind.emptyText) { try await subject.save(name: "Name", text: "  ") }
        await #expect(throws: PromptRefusalKind.textTooLong) { try await subject.save(name: "Name", text: longText) }
        await #expect(throws: PromptRefusalKind.duplicateName) { try await subject.save(name: "summarise", text: "Text") }

        #expect(subject.prompts.map(\.name) == ["Summarise"])
        #expect(saved.values.isEmpty)
    }

    @Test func `a full list takes no new prompt but still lets one be changed`() async throws {
        let full = (0..<PromptRules.maximumCount).map { SavedPrompt(name: "Prompt \($0)", text: "Text") }
        let subject = try await makeTestSubject(holding: full)

        await #expect(throws: PromptRefusalKind.full) { try await subject.save(name: "One more", text: "Text") }
        try await subject.save(name: "Renamed", text: "Text", as: full[3].id)

        #expect(subject.prompts.count == PromptRules.maximumCount)
        #expect(subject.prompts.first?.name == "Renamed")
    }

    @Test func `a change that cannot be written is undone`() async throws {
        let held = SavedPrompt(name: "Summarise", text: "Summarise this.")
        let subject = PromptStore(provider: PromptDataProvider(load: { [held] }, save: { _ in throw URLError(.cannotWriteToFile) }))
        try await subject.load()

        await #expect(throws: PromptRefusalKind.notStored) { try await subject.save(name: "Translate", text: "Translate this.") }
        await #expect(throws: URLError.self) { try await subject.delete(held.id) }
        await #expect(throws: URLError.self) { try await subject.eraseAll() }

        #expect(subject.prompts == [held])
    }

    @Test func `deleting and erasing leave nothing in the list or on disk`() async throws {
        let saved = Recorder<[SavedPrompt]>()
        let first = SavedPrompt(name: "Summarise", text: "Summarise this.")
        let second = SavedPrompt(name: "Translate", text: "Translate this.")
        let subject = try await makeTestSubject(holding: [first, second], saved: saved)

        try await subject.delete(first.id)
        #expect(subject.prompts == [second])
        #expect(saved.values.last == [second])

        try await subject.eraseAll()
        #expect(subject.prompts.isEmpty)
        #expect(saved.values.last == [])
    }
}
