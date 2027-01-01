import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// When the older turns of a long chat are summarised, where the cut falls, and how the summary is kept.
struct ChatCompactorTests {
    /// A chat of questions and replies in turn, each counted as a thousand tokens by `size`.
    private static func chat(_ count: Int) -> [Message] {
        (0..<count).map { Message(role: $0.isMultiple(of: 2) ? .user : .assistant, text: "\($0)") }
    }

    /// Every message a thousand tokens, but for those whose text names a size of its own.
    private static func size(_ message: Message) -> Int {
        message.text.hasPrefix("size:") ? Int(message.text.dropFirst(5)) ?? 0 : 1000
    }

    private func plan(_ history: [Message], limit: Int? = nil) -> CompactionPlan? {
        ChatCompactor.plan(for: history, limit: limit, estimate: Self.size)
    }

    @Test func `a chat under the threshold is left as it is`() {
        #expect(plan(Self.chat(24)) == nil)
    }

    @Test func `a long chat keeps its newest eight thousand tokens and summarises the rest`() throws {
        let history = Self.chat(30)

        let plan = try #require(plan(history))

        #expect(plan.summarised == Array(history[..<22]))
        #expect(plan.firstKeptID == history[22].id)
        #expect(plan.previousSummary == nil)
    }

    @Test func `the kept turns begin with a message of the user's, never with a reply`() throws {
        // The budget ends on the reply at 23, so the cut moves on to the question after it.
        let history = Self.chat(31)

        let plan = try #require(plan(history))

        #expect(plan.firstKeptID == history[24].id)
        #expect(history[24].role == .user)
    }

    @Test func `the user's last message is kept even when it alone is larger than the kept turns may be`() throws {
        let history = Self.chat(24) + [Message(role: .user, text: "size:9000"), Message(role: .assistant, text: "size:100")]

        let plan = try #require(plan(history))

        #expect(plan.firstKeptID == history[24].id)
        #expect(plan.summarised.count == 24)
    }

    @Test func `a chat many times over the limit is summarised a piece at a time, each piece within half the limit`() throws {
        // Two hundred thousand tokens for a model that takes thirty-two thousand, as an imported chat can be.
        var history = Self.chat(200)

        let first = try #require(plan(history, limit: 32_000))
        history[16] = history[16].summarising("So far.")
        let second = try #require(plan(history, limit: 32_000))

        #expect(ChatCompactor.maximumSummarisedTokens(limit: 32_000) == 16_000 && ChatCompactor.maximumSummarisedTokens(limit: nil) == 24_000)
        #expect(first.summarised == Array(history[..<16]))
        #expect(first.firstKeptID == history[16].id && history[16].role == .user && first.previousSummary == nil)
        // The summary so far is carried in the next request, so it counts towards what that request may hold.
        #expect(second.summarised == Array(history[16..<30]) && second.previousSummary == "So far.")
        #expect(second.firstKeptID == history[30].id)
    }

    @Test func `a model known to take little is summarised for sooner, and keeps fewer turns`() throws {
        let history = Self.chat(8)

        #expect(plan(history) == nil)
        // The newest two thousand tokens are kept, and of the six thousand before them one request carries four.
        #expect(try #require(plan(history, limit: 8000)).firstKeptID == history[4].id)
        #expect(try #require(plan(Array(history.prefix(7)), limit: 8000)).summarised.count == 4)
        #expect(ChatCompactor.threshold(limit: 8000) == 6000)
        #expect(ChatCompactor.threshold(limit: 200_000) == 24_000)
    }

    @Test func `only what follows the standing summary is weighed, and the new summary takes its place`() throws {
        var history = Self.chat(40)
        history[30] = history[30].summarising("Earlier.")
        #expect(plan(history) == nil)

        history[30] = Self.chat(40)[30]
        history[10] = history[10].summarising("Earlier.")
        let plan = try #require(plan(history))

        #expect(plan.summarised == Array(history[10..<32]))
        #expect(plan.previousSummary == "Earlier.")
        #expect(plan.firstKeptID == history[32].id)
    }

    @Test func `a chat already cut down to its recent turns has nothing older left to summarise`() {
        let history = [Message(role: .user, text: "size:30000"), Message(role: .assistant, text: "size:100")]

        #expect(plan(history) == nil)
    }

    // MARK: Keeping the summary

    @Test func `the summary goes to the wire and back, and is left out of a message that has none`() throws {
        let messages = [Message(role: .user, text: "One"), Message(role: .user, text: "Two").summarising("Earlier.")]
        let conversation = Conversation(title: "Long", messages: messages)

        let written = try SyncWire.json(from: ConversationBodyDTO(from: conversation))
        let back = try Conversation(from: SyncWire.decode(ConversationBodyDTO.self, from: written), id: conversation.id, modifiedAt: Date())
        let fields = written.objectValue?["messages"]?.arrayValue?.map { $0.objectValue ?? [:] } ?? []

        #expect(back.messages.map(\.contextSummary) == [nil, "Earlier."])
        #expect(fields.map { $0["contextSummary"] } == [nil, .string("Earlier.")])
    }

    @Test func `a saved chat keeps its summary, and one saved before summaries existed still loads`() throws {
        let plain = Conversation(title: "Old", messages: [Message(role: .user, text: "One")])
        let summarised = plain.replacing(plain.messages[0].summarising("Earlier."))

        let old = try JSONEncoder().encode(plain)

        #expect(String(bytes: old, encoding: .utf8)?.contains("contextSummary") == false)
        #expect(try JSONDecoder().decode(Conversation.self, from: old) == plain)
        #expect(try JSONDecoder().decode(Conversation.self, from: JSONEncoder().encode(summarised)) == summarised)
    }
}
