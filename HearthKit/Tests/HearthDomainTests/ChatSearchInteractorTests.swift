import Foundation
@testable import HearthDomain
import Testing

/// Reading the saved chats for a search: once for each state of them, shared by the searches that overlap.
struct ChatSearchInteractorTests {
    private static let moment = Date(timeIntervalSince1970: 1_800_000_000)

    /// A chat with the given title and messages, the user's and the app's by turns.
    private func chat(_ title: String, _ texts: [String]) -> Conversation {
        let messages = texts.enumerated().map { Message(role: $0.offset.isMultiple(of: 2) ? .user : .assistant, text: $0.element) }
        return Conversation(title: title, messages: messages, createdAt: Self.moment, updatedAt: Self.moment)
    }

    /// Counts across tasks.
    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var stored = 0

        var count: Int {
            lock.withLock { stored }
        }

        func add() {
            lock.withLock { stored += 1 }
        }
    }

    @Test func `the chats are read once for searches that overlap, kept until a chat changes, and given up when asked`() async {
        let readings = Counter()
        let subject = ChatSearchInteractor { conversations in
            readings.add()
            return ChatSearchIndex(conversations: conversations)
        }
        let garden = chat("Garden", ["Plant the tomatoes."])

        async let first = subject.results(for: "tomatoes", in: [garden], scope: ChatSearchScope())
        async let second = subject.results(for: "garden", in: [garden], scope: ChatSearchScope())
        #expect(await first.map(\.conversationID) == [garden.id])
        #expect(await second.map(\.conversationID) == [garden.id])
        #expect(await subject.results(for: "basil", in: [garden], scope: ChatSearchScope()).isEmpty)
        #expect(readings.count == 1)

        let changed = garden.updating(messages: garden.messages + [Message(role: .assistant, text: "And the basil.")]).modified(at: Self.moment + 1)
        #expect(await subject.results(for: "basil", in: [changed], scope: ChatSearchScope()).first?.match?.messageID == changed.messages[1].id)
        #expect(readings.count == 2)

        await subject.forget()
        #expect(await subject.results(for: "basil", in: [changed], scope: ChatSearchScope()).count == 1)
        #expect(readings.count == 3)
    }

    @Test func `giving up what was read while the chats are being read upsets neither the search waiting nor the next`() async {
        let readings = Counter()
        let gate = DispatchSemaphore(value: 0)
        let subject = ChatSearchInteractor { conversations in
            readings.add()
            gate.wait()
            return ChatSearchIndex(conversations: conversations)
        }
        let garden = chat("Garden", ["Plant the tomatoes."])

        let waiting = Task { await subject.results(for: "tomatoes", in: [garden], scope: ChatSearchScope()) }
        while readings.count < 1 {
            await Task.yield()
        }
        await subject.forget()
        let next = Task { await subject.results(for: "plant", in: [garden], scope: ChatSearchScope()) }
        while readings.count < 2 {
            await Task.yield()
        }
        gate.signal()
        gate.signal()

        #expect(await waiting.value.first?.match?.snippet.emphasis == [10..<18])
        #expect(await next.value.first?.match?.snippet.emphasis == [0..<5])
        // What the later reading gave is kept: a third search reads nothing.
        #expect(await subject.results(for: "garden", in: [garden], scope: ChatSearchScope()).count == 1)
        #expect(readings.count == 2)
    }

    @Test func `a search that was cancelled gives nothing, and the next one is answered all the same`() async {
        let subject = ChatSearchInteractor()
        let garden = chat("Garden", ["Plant the tomatoes."])

        let overtaken = Task { await subject.results(for: "tomatoes", in: [garden], scope: ChatSearchScope()) }
        overtaken.cancel()

        #expect(await overtaken.value.isEmpty)
        #expect(await subject.results(for: "tomatoes", in: [garden], scope: ChatSearchScope()).map(\.conversationID) == [garden.id])
    }
}
