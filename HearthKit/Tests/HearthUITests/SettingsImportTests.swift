import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// The settings' row for bringing chats in from a ChatGPT export: what it says afterwards, and that it cannot be
/// used again while a file is being read.
@MainActor
struct SettingsImportTests {
    private let address = URL(filePath: "/conversations.json")

    @Test func `the result says how many came in, and the rest only where there is something to say`() async {
        let fixture = SettingsPresenterTests.Fixture()
        let subject = fixture.makeTestSubject()

        fixture.importChats = { _ in ChatImportInteractor.Outcome(importedCount: 42) }
        await subject.importChatsAction(from: address)
        #expect(subject.viewModel.chatImport == .succeeded("Imported 42 chats."))

        fixture.importChats = { _ in ChatImportInteractor.Outcome(importedCount: 1, alreadyHereCount: 3, unreadableCount: 2, isCapped: true) }
        await subject.importChatsAction(from: address)
        let expected = "Imported 1 chat. 3 were already here. 2 could not be read. "
            + Strings.importCapped(number: ChatGPTImport.maximumConversations)
        #expect(subject.viewModel.chatImport == .succeeded(expected))
        #expect(fixture.announcements.last == expected)
    }

    @Test func `chats that came in are read for searching by meaning`() async throws {
        let settings = ServerSettings(ollamaAddress: "https://a.example", isMeaningSearchEnabled: true, embeddingModel: "embedder-a")
        let fixture = SettingsPresenterTests.Fixture(settings: settings)
        let subject = fixture.makeTestSubject()
        fixture.importChats = { _ in ChatImportInteractor.Outcome(importedCount: 2) }
        #expect(fixture.meaningSearch.progress == nil)

        await subject.importChatsAction(from: address)

        // The reading goes on in the background, and is given a moment to begin.
        for _ in 0..<300 where fixture.meaningSearch.progress == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(fixture.meaningSearch.progress != nil)
    }

    @Test func `a file that is not an export is said plainly, and so is a picker that could give no file`() async {
        let fixture = SettingsPresenterTests.Fixture()
        let subject = fixture.makeTestSubject()
        fixture.importChats = { _ in throw ChatImportError.notAnExport }

        await subject.importPickedAction(.success(address))
        #expect(subject.viewModel.chatImport == .failed(Strings.importNotAnExport))
        #expect(fixture.announcements.last == Strings.importNotAnExport)

        await subject.importPickedAction(.failure(PresenterFixtures.Unreachable()))
        #expect(subject.viewModel.chatImport == .failed(Strings.importUnreadableFile))
    }

    @Test func `while a file is being read the row is off, the picker stays down and a second file is not begun`() async {
        let fixture = SettingsPresenterTests.Fixture()
        let subject = fixture.makeTestSubject()
        var startedCount = 0
        var finish: CheckedContinuation<Void, Never>?
        fixture.importChats = { _ in
            startedCount += 1
            await withCheckedContinuation { finish = $0 }
            return ChatImportInteractor.Outcome(importedCount: 2)
        }

        let first = Task { await subject.importChatsAction(from: address) }
        while finish == nil {
            await Task.yield()
        }
        #expect(subject.isImportingChats)
        subject.chooseImportFileAction()
        await subject.importChatsAction(from: address)
        // Opening the settings again while it works does not forget that it is working.
        subject.fillFromSaved()
        #expect(!subject.viewModel.isChoosingImportFile)
        #expect(startedCount == 1)
        #expect(subject.isImportingChats)

        finish?.resume()
        await first.value
        #expect(subject.viewModel.chatImport == .succeeded("Imported 2 chats."))
        subject.chooseImportFileAction()
        #expect(subject.viewModel.isChoosingImportFile)
    }

    @Test func `erasing everything gives up a file being read and waits for it to end before anything is erased`() async throws {
        let fixture = SettingsPresenterTests.Fixture()
        try await fixture.conversationStore.load()
        let subject = fixture.makeTestSubject()
        var isReading = false
        /// How many chats were held when the import ended; `nil` while it has not.
        var heldAtEnd: Int?
        fixture.importChats = { _ in
            isReading = true
            while !Task.isCancelled {
                await Task.yield()
            }
            heldAtEnd = fixture.conversationStore.conversations.count
            throw CancellationError()
        }

        let importing = Task { await subject.importChatsAction(from: address) }
        while !isReading {
            await Task.yield()
        }
        await subject.eraseAction()

        // The import had ended while the chats were still there, so nothing of it could follow the erasing.
        #expect(heldAtEnd == 1)
        #expect(fixture.conversationStore.conversations.isEmpty)
        #expect(fixture.eraseCount == 1)
        #expect(subject.viewModel.chatImport == .idle)
        #expect(!subject.isImportingChats)
        #expect(fixture.announcements.isEmpty)
        await subject.settleImport()
        await importing.value
    }
}
