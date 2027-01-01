import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// The speed and size of a reply: kept when it finishes, by each version for itself, and worded for the line under it.
@MainActor
struct ChatStatisticsTests {
    private static let fast = ReplyStatistics(outputTokens: 512, generationSeconds: 12.25, promptTokens: 1204)
    private static let slow = ReplyStatistics(outputTokens: 1, generationSeconds: 0.5, promptTokens: 1)

    @Test func `a finished reply keeps the server's figures, and they are saved with it`() async throws {
        let fixture = ChatCompareTests.Fixture()
        let subject = try await fixture.makeTestSubject()
        fixture.server.withLock { $0.statistics = Self.fast }

        await subject.submit(Message(role: .user, text: "And basil?"))

        let reply = try #require(subject.viewModel.conversation.messages.last)
        #expect(reply.text == "An answer from gemma4.")
        #expect(reply.statistics?.outputTokens == 512)
        #expect(reply.statistics?.generationSeconds == 12.25)
        #expect(reply.statistics?.promptTokens == 1204)
        #expect(reply.statistics?.firstWordSeconds != nil)
        #expect(fixture.conversationStore.conversation(for: fixture.garden.id)?.messages.last?.statistics == reply.statistics)
    }

    @Test func `each version of a reply keeps its own figures, and one from a server that gives none keeps none`() async throws {
        let fixture = ChatCompareTests.Fixture()
        let subject = try await fixture.makeTestSubject()
        fixture.server.withLock { $0.statistics = Self.fast }
        await subject.askAnotherModelAction(ChatCompareTests.Fixture.other)
        fixture.server.withLock { $0.statistics = Self.slow }

        await subject.regenerateAction()

        let reply = try #require(subject.viewModel.conversation.messages.last)
        #expect(reply.allVersions.map(\.statistics?.outputTokens) == [nil, 512, 1])
        await subject.selectVersionAction(1, of: reply.id)
        #expect(subject.viewModel.conversation.messages.last?.statistics?.outputTokens == 512)
        #expect(subject.viewModel.conversation.messages.last?.allVersions.map(\.statistics?.outputTokens) == [nil, 512, 1])
    }

    @Test func `a reply that is stopped keeps what arrived and no figures`() async throws {
        let fixture = ChatCompareTests.Fixture()
        let subject = try await fixture.makeTestSubject()
        fixture.server.withLock { state in
            state.statistics = Self.fast
            state.isHanging = true
        }
        let written = Task { await subject.submit(Message(role: .user, text: "And basil?")) }
        for _ in 0..<400 where subject.viewModel.conversation.messages.last?.text != "An answer from gemma4." {
            try? await Task.sleep(for: .milliseconds(10))
        }

        await subject.stopAction()
        await written.value

        let reply = try #require(subject.viewModel.conversation.messages.last)
        #expect(reply.text == "An answer from gemma4.")
        #expect(reply.statistics == nil)
        #expect(fixture.conversationStore.conversation(for: fixture.garden.id)?.messages.last?.statistics == nil)
    }

    @Test func `the line names the known figures in order, and one token is not called tokens`() {
        let formatter = ReplyStatisticsFormatter(locale: Locale(identifier: "en_US"))
        let full = formatter.parts(for: ReplyStatistics(outputTokens: 512, generationSeconds: 12.25, promptTokens: 1204, firstWordSeconds: 0.75))
        let single = formatter.parts(for: Self.slow)

        #expect(full.caption == "42 tokens/s · 512 tokens · 1,204 in prompt · first word 0.8 s")
        #expect(full.spokenCaption == "42 tokens per second, 512 tokens written, 1,204 tokens in the prompt, first word after 0.8 seconds")
        #expect(single.caption == "2.0 tokens/s · 1 token · 1 in prompt")
        #expect(single.spokenCaption == "2.0 tokens per second, 1 token written, 1 token in the prompt")
    }
}
