import Foundation
@testable import HearthDomain
import Testing

/// Bringing the chats of an export into the store: where they land, what sync is told, and what is left alone.
@MainActor
struct ChatImportInteractorTests {
    /// What a disk that cannot be written to throws.
    private struct DiskFull: Error {}

    /// A store that holds the given chats, the interactor over it, and a record of what was written and told.
    @MainActor
    final class Fixture {
        let store: ConversationStore
        let saved = Recorder<Conversation>()
        private(set) var changes: [SyncLocalChangeKind] = []
        /// The file that is "chosen", whatever address is given.
        var file = Data()
        /// How many more chats can be written before the disk is full; `nil` for a disk with room.
        var room: Int?
        static let now = Date(timeIntervalSince1970: 2_000_000_000)

        init(stored: [Conversation] = []) async throws {
            let saved = saved
            let gate = Gate()
            store = ConversationStore(
                provider: ConversationDataProvider(
                    loadAll: { stored },
                    save: {
                        try await gate.pass()
                        saved.record($0)
                    },
                    delete: { _ in },
                    deleteAll: {}
                ),
                clock: { Fixture.now }
            )
            self.gate = gate
            try await store.load()
            store.onLocalChange = { [weak self] in self?.changes.append($0) }
        }

        private let gate: Gate

        func makeTestSubject() async -> ChatImportInteractor {
            await gate.set(room: room)
            let file = file
            return ChatImportInteractor(store: store, pictureLabel: "[picture]") { _ in file }
        }
    }

    /// Lets a set number of writes through, then fails the rest.
    private actor Gate {
        private var room: Int?

        func set(room: Int?) {
            self.room = room
        }

        func pass() throws {
            guard let left = room else {
                return
            }
            guard left > 0 else {
                throw DiskFull()
            }
            room = left - 1
        }
    }

    /// Holds the first write that reaches it until a test lets it go; any later one passes straight through.
    @MainActor
    private final class Hold {
        private(set) var release: CheckedContinuation<Void, Never>?
        private var hasHeld = false

        func wait() async {
            guard !hasHeld else {
                return
            }
            hasHeld = true
            await withCheckedContinuation { release = $0 }
        }
    }

    private static let address = URL(filePath: "/conversations.json")

    /// A chat of one question and one answer, last active at the given time.
    private static func chat(_ id: String, updated: Int) -> String {
        """
        {"title": "\(id)", "create_time": \(updated - 10), "update_time": \(updated), "conversation_id": "\(id)", "current_node": "a",
         "mapping": {
          "u": {"parent": null, "children": ["a"], "message": {"author": {"role": "user"}, "content": {"content_type": "text", "parts": ["Hi"]}}},
          "a": {"parent": "u", "children": [], "message": {"author": {"role": "assistant"}, "content": {"content_type": "text", "parts": ["Hello"]}}}
         }}
        """
    }

    private static func file(_ chats: [String]) -> Data {
        Data("[\(chats.joined(separator: ","))]".utf8)
    }

    @Test func `imported chats are written, listed by their own dates, stamped as changed now, and sync is told once`() async throws {
        let existing = Conversation(title: "Mine", updatedAt: Date(timeIntervalSince1970: 200))
        let fixture = try await Fixture(stored: [existing])
        fixture.file = Self.file([Self.chat("old", updated: 100), Self.chat("new", updated: 300), "7"])

        let outcome = try await fixture.makeTestSubject().importChatGPT(from: Self.address)

        #expect(outcome == ChatImportInteractor.Outcome(importedCount: 2, unreadableCount: 1))
        #expect(fixture.store.conversations.map(\.title) == ["new", "Mine", "old"])
        #expect(fixture.saved.values.map(\.title) == ["old", "new"])
        #expect(fixture.saved.values.allSatisfy { $0.modifiedAt == Fixture.now && !$0.isPrivate && $0.modelID == nil })
        #expect(fixture.changes.count == 1)
    }

    @Test func `importing the same file again adds nothing and changes no chat that is held`() async throws {
        let fixture = try await Fixture()
        fixture.file = Self.file([Self.chat("one", updated: 100), Self.chat("two", updated: 200)])
        let subject = await fixture.makeTestSubject()
        try await subject.importChatGPT(from: Self.address)
        let id = try #require(fixture.store.conversations.last?.id)
        try await fixture.store.rename(id, to: "Renamed here")
        let held = fixture.store.conversations

        let outcome = try await subject.importChatGPT(from: Self.address)

        #expect(outcome == ChatImportInteractor.Outcome(importedCount: 0, alreadyHereCount: 2))
        #expect(fixture.store.conversations == held)
        #expect(fixture.saved.values.count == 3)
    }

    @Test func `the largest file read is an eighth of the device's memory, and never more than the limit for any device`() throws {
        let megabyte = 1024 * 1024
        let file = FileManager.default.temporaryDirectory.appending(path: "hearth-import-\(UUID().uuidString).json")
        try Data(repeating: 0x20, count: 1024).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        #expect(ChatImportInteractor.maximumFileBytes(physicalMemory: UInt64(2048 * megabyte)) == 256 * megabyte)
        #expect(ChatImportInteractor.maximumFileBytes(physicalMemory: UInt64(16 * 1024 * megabyte)) == 400 * megabyte)
        #expect(try ChatImportInteractor.readFile(at: file, physicalMemory: 8 * 1024).count == 1024)
        #expect(throws: ChatImportError.fileTooLarge) {
            try ChatImportInteractor.readFile(at: file, physicalMemory: 8 * 1023)
        }
    }

    @Test func `a file that is not an export, or cannot be read, is refused and nothing is added`() async throws {
        let fixture = try await Fixture()
        fixture.file = Data("{\"hello\": true}".utf8)

        await #expect(throws: ChatImportError.notAnExport) {
            try await fixture.makeTestSubject().importChatGPT(from: Self.address)
        }
        let unreadable = ChatImportInteractor(store: fixture.store, pictureLabel: "") { _ in throw DiskFull() }
        await #expect(throws: ChatImportError.unreadableFile) {
            try await unreadable.importChatGPT(from: Self.address)
        }
        #expect(fixture.store.conversations.isEmpty)
        #expect(fixture.changes.isEmpty)
    }

    @Test func `when the disk fills part of the way, what was written is kept and listed, and trying again carries on`() async throws {
        let fixture = try await Fixture()
        fixture.file = Self.file([Self.chat("one", updated: 100), Self.chat("two", updated: 200)])
        fixture.room = 1

        await #expect(throws: ChatImportError.saveFailed) {
            try await fixture.makeTestSubject().importChatGPT(from: Self.address)
        }
        #expect(fixture.store.conversations.map(\.title) == ["one"])

        fixture.room = nil
        let outcome = try await fixture.makeTestSubject().importChatGPT(from: Self.address)
        #expect(outcome == ChatImportInteractor.Outcome(importedCount: 1, alreadyHereCount: 1))
        #expect(fixture.store.conversations.map(\.title) == ["two", "one"])
    }

    @Test func `an import given up part of the way writes nothing more, and what was written is listed`() async throws {
        let saved = Recorder<Conversation>()
        let hold = Hold()
        let store = ConversationStore(
            provider: ConversationDataProvider(
                loadAll: { [] },
                save: { chat in
                    // The first write waits until the test lets it go, by which time the import has been given up.
                    await hold.wait()
                    saved.record(chat)
                },
                delete: { _ in },
                deleteAll: {}
            ),
            clock: { Fixture.now }
        )
        try await store.load()
        let file = Self.file([Self.chat("one", updated: 100), Self.chat("two", updated: 200), Self.chat("three", updated: 300)])
        let subject = ChatImportInteractor(store: store, pictureLabel: "[picture]") { _ in file }

        let importing = Task { try await subject.importChatGPT(from: Self.address) }
        while hold.release == nil {
            await Task.yield()
        }
        importing.cancel()
        hold.release?.resume()

        await #expect(throws: CancellationError.self) {
            try await importing.value
        }
        #expect(saved.values.map(\.title) == ["one"])
        #expect(store.conversations.map(\.title) == ["one"])
    }

    @Test func `an import given up while its file is read hands nothing to the store`() async throws {
        let fixture = try await Fixture()
        fixture.file = Self.file([Self.chat("one", updated: 100)])
        let subject = await fixture.makeTestSubject()

        let importing = Task {
            // Given up before it begins, which is seen once the file has been read and before anything is written.
            withUnsafeCurrentTask { $0?.cancel() }
            return try await subject.importChatGPT(from: Self.address)
        }

        await #expect(throws: CancellationError.self) {
            try await importing.value
        }
        #expect(fixture.saved.values.isEmpty)
        #expect(fixture.store.conversations.isEmpty)
    }
}
