import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// Tidying the memories from the settings: the model proposes, the user approves, and only then does anything change.
@MainActor
struct MemoryTidyTests {
    /// Eight memories, two of which say the same thing and one of which a later one contradicts.
    private static let notes = [
        "Likes tea.", "Lives in Perth.", "Has a dog.", "Likes green tea.", "Works from home.", "Lives in Hobart now.", "Cycles to the shops.",
        "How to write emails: short, no greeting."
    ]
    /// The same list tidied: the two about tea merged, and Perth dropped for Hobart.
    private static let tidied = "- Likes tea, green above all.\n- Has a dog.\n- Works from home.\n- Lives in Hobart now.\n"
        + "- Cycles to the shops.\n- How to write emails: short, no greeting."

    /// The settings on the memory page with the given memories saved, over a model that answers a side request
    /// with the given text, or cannot be reached when there is none.
    ///
    /// - Parameter failingToWrite: A note that cannot be written: saving a list that holds it fails, as a full disk would.
    private func makeTestSubject(
        answer: String? = MemoryTidyTests.tidied,
        notes: [String] = MemoryTidyTests.notes,
        failingToWrite unwritable: String? = nil
    ) async throws -> (subject: SettingsPresenter, fixture: SettingsPresenterTests.Fixture) {
        let fixture = SettingsPresenterTests.Fixture()
        fixture.memoryStore = MemoryStore(provider: MemoryDataProvider(load: { [] }, save: { memories in
            if memories.contains(where: { $0.text == unwritable }) {
                throw CocoaError(.fileWriteOutOfSpace)
            }
        }))
        let provider = ChatDataProvider(
            fetchModels: { _ in [] },
            streamChat: { _, _ in AsyncThrowingStream { $0.finish() } },
            complete: { _, _ in
                guard let answer else {
                    throw URLError(.cannotConnectToHost)
                }
                return answer
            }
        )
        fixture.chat = ChatInteractor(chat: provider, search: SearchDataProvider { _, _ in [] })
        for note in notes {
            await fixture.memoryStore.apply(.save(note), isFromUser: false)
        }
        try await fixture.modelStore.refresh(settings: fixture.settingsStore.settings)
        let subject = fixture.makeTestSubject()
        await subject.loadAction()
        subject.viewModel.path = [.memories]
        return (subject, fixture)
    }

    @Test func `a proposal is shown for approval and changes nothing by itself`() async throws {
        let (subject, fixture) = try await makeTestSubject()

        await subject.tidyMemoriesAction()

        let plan = try #require(subject.viewModel.memoryTidyPlan)
                #expect(plan.removed.map(\.text) == ["Likes tea.", "Lives in Perth.", "Likes green tea."])
        #expect(plan.added == ["Likes tea, green above all."])
        #expect(plan.unchangedCount == 5)
        #expect(subject.viewModel.memoryTidy == .idle)
        #expect(fixture.memoryStore.memories.map(\.text) == Self.notes)
    }

    @Test func `Apply forgets what was marked removed, adds what is new, and tells sync of each`() async throws {
        let (subject, fixture) = try await makeTestSubject()
        var changes: [SyncLocalChangeKind] = []
        fixture.memoryStore.onLocalChange = { changes.append($0) }
        await subject.tidyMemoriesAction()

        await subject.applyMemoryTidyAction()

        #expect(fixture.memoryStore.memories.map(\.text) == [
            "Has a dog.", "Works from home.", "Lives in Hobart now.", "Cycles to the shops.", "How to write emails: short, no greeting.",
            "Likes tea, green above all."
        ])
        #expect(changes.count == 4)
        #expect(subject.viewModel.memoryTidyPlan == nil)
        #expect(subject.viewModel.memoryTidy == .succeeded(Strings.tidyDone))
        // With fewer than eight left the button keeps its place while it says how tidying went.
        #expect(!subject.canTidyMemories && subject.showsMemoryTidy)
    }

    @Test func `a new note that cannot be written leaves every memory as it was`() async throws {
        let (subject, fixture) = try await makeTestSubject(failingToWrite: "Likes tea, green above all.")
        await subject.tidyMemoriesAction()

        await subject.applyMemoryTidyAction()

        #expect(fixture.memoryStore.memories.map(\.text) == Self.notes)
        #expect(subject.viewModel.memoryTidy == .failed(Strings.tidyFailed))
        #expect(fixture.announcements.last == Strings.tidyFailed)
    }

    @Test func `Cancel changes nothing`() async throws {
        let (subject, fixture) = try await makeTestSubject()
        await subject.tidyMemoriesAction()

        subject.cancelMemoryTidyAction()
        await subject.applyMemoryTidyAction()

        #expect(fixture.memoryStore.memories.map(\.text) == Self.notes)
        #expect(subject.viewModel.memoryTidyPlan == nil)
    }

    @Test(arguments: ["", MemoryTidyTests.notes.reversed().joined(separator: "\n"), (MemoryTidyTests.notes + ["Owns a boat."]).joined(separator: "\n")])
    func `an empty answer, the same list and a longer one are refused as nothing to tidy`(answer: String) async throws {
        let (subject, fixture) = try await makeTestSubject(answer: answer)

        await subject.tidyMemoriesAction()

        #expect(subject.viewModel.memoryTidy == .succeeded(Strings.tidyNothing))
        #expect(subject.viewModel.memoryTidyPlan == nil)
        #expect(fixture.announcements.last == Strings.tidyNothing)
        #expect(fixture.memoryStore.memories.map(\.text) == Self.notes)
    }

    @Test func `a server that cannot be reached is said beneath the button, and nothing is shown for approval`() async throws {
        let (subject, fixture) = try await makeTestSubject(answer: nil)

        await subject.tidyMemoriesAction()

        #expect(subject.viewModel.memoryTidy == .failed(Strings.errorUnreachable))
        #expect(subject.viewModel.memoryTidyPlan == nil)
        #expect(fixture.memoryStore.memories.map(\.text) == Self.notes)
    }

    @Test func `tidying is not offered for fewer than eight memories, nor while memory is off`() async throws {
        let (few, _) = try await makeTestSubject(notes: Array(Self.notes.prefix(7)))
        let (off, _) = try await makeTestSubject()
        off.viewModel.isMemoryEnabled = false

        await few.tidyMemoriesAction()
        await off.tidyMemoriesAction()

        #expect(!few.canTidyMemories && !few.showsMemoryTidy)
        #expect(!off.canTidyMemories && !off.showsMemoryTidy)
        #expect(few.viewModel.memoryTidy == .idle && off.viewModel.memoryTidy == .idle)
    }
}
