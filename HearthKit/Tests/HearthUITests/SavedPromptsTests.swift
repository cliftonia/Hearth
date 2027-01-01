import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// The saved prompts page of the settings, and the menu of them the composer opens when a slash is typed.
@MainActor
struct SavedPromptsTests {
    private static let summarise = SavedPrompt(name: "Summarise", text: "Summarise this in three points.")
    private static let translate = SavedPrompt(name: "Translate", text: "Translate this into French.")

    private static let explain = SavedPrompt(name: "Explain", text: "Explain {{topic}} to {{audience}}, and {{Topic}} only.")

    /// A chat whose composer can call on the two sample prompts.
    private func makeChat() async throws -> ChatPresenter {
        let store = PresenterFixtures.promptStore([Self.summarise, Self.translate])
        try await store.load()
        return PresenterFixtures.chatPresenter(promptStore: store)
    }

    /// A chat with "/ex" written in it, and what its prompts' own blanks are filled from.
    private func makeChat(clipboard: @escaping @MainActor () -> String? = { nil }) -> ChatPresenter {
        var dependencies = PresenterFixtures.chatDependencies()
        dependencies.now = { PresenterFixtures.moment }
        dependencies.clipboard.text = clipboard
        let subject = ChatPresenter(dependencies: dependencies)
        subject.viewModel.draft = "/ex"
        return subject
    }

    // MARK: Settings

    @Test func `a prompt written on the page is added and the fields are emptied`() async {
        let fixture = SettingsPresenterTests.Fixture()
        let subject = fixture.makeTestSubject()
        #expect(subject.promptsStatus == Strings.promptsNone)
        #expect(!subject.canSavePrompt)

        subject.viewModel.promptNameDraft = "Summarise "
        subject.viewModel.promptTextDraft = "Summarise this in three points."
        #expect(subject.canSavePrompt)
        await subject.savePromptAction()

        #expect(fixture.promptStore.prompts.map(\.name) == ["Summarise"])
        #expect(subject.viewModel.promptNameDraft.isEmpty && subject.viewModel.promptTextDraft.isEmpty)
        #expect(subject.viewModel.promptEdit.error == nil)
        #expect(subject.promptsStatus == Strings.promptsSaved(number: 1))
    }

    @Test func `a tapped prompt is changed in place, and Cancel leaves it as it was`() async throws {
        let fixture = SettingsPresenterTests.Fixture()
        let subject = fixture.makeTestSubject()
        let prompt = try await fixture.promptStore.save(name: "Summarise", text: "Summarise this.")

        subject.editPromptAction(prompt.id)
        #expect(subject.viewModel.promptTextDraft == "Summarise this.")
        subject.viewModel.promptTextDraft = "Never kept"
        subject.cancelPromptEditAction()
        #expect(fixture.promptStore.prompts.first?.text == "Summarise this.")

        subject.editPromptAction(prompt.id)
        subject.viewModel.promptTextDraft = "Summarise this in three points."
        await subject.savePromptAction()

        #expect(fixture.promptStore.prompts.map(\.id) == [prompt.id])
        #expect(fixture.promptStore.prompts.first?.text == "Summarise this in three points.")
        #expect(subject.viewModel.promptEdit.editingID == nil)
    }

    @Test func `a name already taken is said, and what was written stays in the fields`() async throws {
        let fixture = SettingsPresenterTests.Fixture()
        let subject = fixture.makeTestSubject()
        try await fixture.promptStore.save(name: "Summarise", text: "Summarise this.")

        subject.viewModel.promptNameDraft = "summarise"
        subject.viewModel.promptTextDraft = "Another way."
        await subject.savePromptAction()

        #expect(subject.viewModel.promptEdit.error == Strings.promptNameTaken)
        #expect(subject.viewModel.promptTextDraft == "Another way.")
        #expect(fixture.promptStore.prompts.count == 1)
    }

    @Test func `deleting the prompt being changed removes it and empties the fields`() async throws {
        let fixture = SettingsPresenterTests.Fixture()
        let subject = fixture.makeTestSubject()
        let prompt = try await fixture.promptStore.save(name: "Summarise", text: "Summarise this.")
        subject.editPromptAction(prompt.id)

        await subject.deletePromptAction(prompt.id)

        #expect(fixture.promptStore.prompts.isEmpty)
        #expect(subject.viewModel.promptEdit.editingID == nil)
        #expect(subject.viewModel.promptNameDraft.isEmpty)
    }

    // MARK: Composer

    @Test func `typing a slash opens the menu on the prompts that match, and a space closes it`() async throws {
        let subject = try await makeChat()

        subject.viewModel.draft = "/tr"
        subject.draftChangedAction()
        #expect(subject.viewModel.openDropdown == .prompts)
        #expect(subject.promptMatches == [Self.translate])

        subject.viewModel.draft = "/tr "
        subject.draftChangedAction()
        #expect(subject.viewModel.openDropdown == nil)
    }

    @Test func `what is written in a blank is kept with the chat while the sheet is open`() {
        let subject = makeChat()
        subject.choosePromptAction(Self.explain)
        var fields = subject.viewModel.promptBlanks?.fields ?? []
        fields[0].value = "tides"

        subject.promptBlanksChangedAction(fields)

        #expect(subject.viewModel.promptBlanks?.fields.first?.value == "tides")
    }

    @Test func `a slash alone with nothing saved opens the menu to say so, and a second letter closes it`() {
        let subject = ChatPresenter(dependencies: PresenterFixtures.chatDependencies())

        subject.viewModel.draft = "/"
        subject.draftChangedAction()
        #expect(subject.isPromptHintShown)
        #expect(subject.viewModel.openDropdown == .prompts)

        subject.viewModel.draft = "/s"
        subject.draftChangedAction()
        #expect(!subject.isPromptHintShown)
        #expect(subject.viewModel.openDropdown == nil)
    }

    @Test func `a slash alone with prompts saved offers them and not the line that says there are none`() async throws {
        let subject = try await makeChat()

        subject.viewModel.draft = "/"
        subject.draftChangedAction()

        #expect(!subject.isPromptHintShown)
        #expect(subject.promptMatches.count == 2)
    }

    @Test func `choosing a prompt replaces what was written with its text and closes the menu`() async throws {
        let subject = try await makeChat()
        subject.viewModel.draft = "/sum"
        subject.draftChangedAction()

        subject.choosePromptAction(Self.summarise)
        subject.draftChangedAction()

        #expect(subject.viewModel.draft == "Summarise this in three points.")
        #expect(subject.viewModel.openDropdown == nil)
    }

    @Test func `a draft that matches no prompt leaves another menu as it is`() async throws {
        let subject = try await makeChat()
        subject.viewModel.openDropdown = .models

        subject.viewModel.draft = "/nothing"
        subject.draftChangedAction()

        #expect(subject.viewModel.openDropdown == .models)
    }

    @Test func `Return takes the first prompt on offer only while the menu is open`() async throws {
        let subject = try await makeChat()
        subject.viewModel.draft = "/sum"
        #expect(!subject.chooseFirstPromptAction())
        #expect(subject.viewModel.draft == "/sum")

        subject.draftChangedAction()
        #expect(subject.chooseFirstPromptAction())
        #expect(subject.viewModel.draft == Self.summarise.text)
    }

    // MARK: Blanks

    @Test func `choosing a prompt with blanks asks for them and leaves what was written`() {
        let subject = makeChat()
        subject.viewModel.openDropdown = .prompts

        subject.choosePromptAction(Self.explain)

        #expect(subject.viewModel.promptBlanks?.fields.map(\.name) == ["topic", "audience"])
        #expect(subject.viewModel.draft == "/ex")
        #expect(subject.viewModel.openDropdown == nil)
    }

    @Test func `Insert writes the prompt with its blanks filled, an empty one with nothing`() {
        let subject = makeChat()
        subject.choosePromptAction(Self.explain)
        var fields = subject.viewModel.promptBlanks?.fields ?? []
        fields[0].value = "tides"

        subject.insertPromptBlanksAction(fields)

        #expect(subject.viewModel.draft == "Explain tides to , and tides only.")
        #expect(subject.viewModel.promptBlanks == nil)
    }

    @Test func `Cancel closes the sheet and leaves what was written`() {
        let subject = makeChat()
        subject.choosePromptAction(Self.explain)
        subject.cancelPromptBlanksAction()

        #expect(subject.viewModel.draft == "/ex")
        #expect(subject.viewModel.promptBlanks == nil)
    }

    @Test func `the date and time are filled in without asking, and the clipboard is not read`() {
        var clipboardReadCount = 0
        let subject = makeChat(clipboard: {
            clipboardReadCount += 1
            return "copied"
        })
        let moment = PromptBlanks.BuiltIns(now: Date(timeIntervalSince1970: 1_800_000_000), clipboard: "")

        subject.choosePromptAction(SavedPrompt(name: "Diary", text: "Diary for {{date}}, {{time}}"))

        #expect(subject.viewModel.promptBlanks == nil)
        #expect(subject.viewModel.draft == "Diary for \(moment.date), \(moment.time)")
        #expect(clipboardReadCount == 0)
    }

    @Test func `the clipboard is read for a prompt that asks for it`() {
        let subject = makeChat(clipboard: { "copied words" })

        subject.choosePromptAction(SavedPrompt(name: "Tidy", text: "Tidy this: {{clipboard}}"))

        #expect(subject.viewModel.draft == "Tidy this: copied words")
    }
}
