import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// How fast and how long a reply was: read from the server, summed over a turn, kept with each attempt, and written.
struct ReplyStatisticsTests {
    private static let english = ReplyStatisticsFormatter(locale: Locale(identifier: "en_US"))
    private static let full = ReplyStatistics(outputTokens: 512, generationSeconds: 12.25, promptTokens: 1204, firstWordSeconds: 0.75)

    // MARK: Working out and writing the figures

    @Test func `the speed is the tokens written over the time they took, written whole from ten up`() {
        let parts = Self.english.parts(for: Self.full)

        #expect(ReplyStatisticsFormatter.tokensPerSecond(Self.full) == 512 / 12.25)
        #expect(parts == ReplyStatisticsFormatter.Parts(tokensPerSecond: "42", outputTokens: 512, promptTokens: 1204, firstWordSeconds: "0.8"))
    }

    @Test(arguments: [(48, 10.0, "4.8"), (99, 10.0, "9.9"), (999, 100.0, "10"), (100, 10.0, "10"), (3000, 2.0, "1,500")])
    func `a speed under ten keeps one decimal place, and one that rounds to ten does not`(tokens: Int, seconds: Double, expected: String) {
        let parts = Self.english.parts(for: ReplyStatistics(outputTokens: tokens, generationSeconds: seconds))

        #expect(parts.tokensPerSecond == expected)
    }

    @Test func `numbers are written the way the user's region writes them`() {
        let german = ReplyStatisticsFormatter(locale: Locale(identifier: "de_DE"))

        #expect(german.parts(for: ReplyStatistics(outputTokens: 48, generationSeconds: 10)).tokensPerSecond == "4,8")
    }

    @Test(arguments: [0.0, -1.0, nil])
    func `no speed is worked out from a time that is nothing or missing`(seconds: Double?) {
        let statistics = ReplyStatistics(outputTokens: 512, generationSeconds: seconds, promptTokens: 1204)

        #expect(ReplyStatisticsFormatter.tokensPerSecond(statistics) == nil)
        #expect(Self.english.parts(for: statistics) == ReplyStatisticsFormatter.Parts(
            tokensPerSecond: nil, outputTokens: 512, promptTokens: 1204, firstWordSeconds: nil
        ))
    }

    @Test func `only the figures that are known are shown, and without any from the server nothing is`() {
        let promptOnly = Self.english.parts(for: ReplyStatistics(promptTokens: 30))

        #expect(promptOnly == ReplyStatisticsFormatter.Parts(tokensPerSecond: nil, outputTokens: nil, promptTokens: 30, firstWordSeconds: nil))
        #expect(!promptOnly.isEmpty)
        #expect(Self.english.parts(for: nil).isEmpty)
        #expect(Self.english.parts(for: ReplyStatistics(firstWordSeconds: 0.5)).isEmpty)
        #expect(Self.english.parts(for: ReplyStatistics(outputTokens: 0, generationSeconds: 0, promptTokens: 0)).isEmpty)
    }

    // MARK: From the server

    @Test func `the figures are read from the last piece of a reply, its time in seconds`() throws {
        let last = try OllamaChatChunkDTO(line: #"{"done":true,"prompt_eval_count":1204,"eval_count":512,"eval_duration":12250000000}"#)
        let earlier = try OllamaChatChunkDTO(line: #"{"message":{"role":"assistant","content":"Hi"},"done":false}"#)
        let silent = try OllamaChatChunkDTO(line: #"{"message":{"role":"assistant","content":""},"done":true}"#)

        #expect(ReplyStatistics(from: last) == ReplyStatistics(outputTokens: 512, generationSeconds: 12.25, promptTokens: 1204))
        #expect(ReplyStatistics(from: earlier) == nil)
        #expect(ReplyStatistics(from: silent) == nil)
    }

    @Test func `a turn that went back to the web sums what was written and keeps the last call's prompt`() async throws {
        let fixture = InteractorHarness.makeTestSubject(
            rounds: [
                [.searchRequested(SearchRequest(query: "tides")), .statistics(ReplyStatistics(outputTokens: 20, generationSeconds: 1, promptTokens: 100))],
                [.text("High at six."), .statistics(ReplyStatistics(outputTokens: 80, generationSeconds: 3, promptTokens: 900))]
            ],
            search: { _ in [InteractorHarness.source] }
        )

        let events = try await InteractorHarness.events(fixture.subject.run(InteractorHarness.turn(searchMode: .automatic)))

        // The harness's clock stands still, so the first word is timed at nothing.
        #expect(events.last == .statistics(ReplyStatistics(outputTokens: 100, generationSeconds: 4, promptTokens: 900, firstWordSeconds: 0)))
        #expect(events.count { if case .statistics = $0 { true } else { false } } == 1)
    }

    @Test func `a server that reports nothing leaves a turn without figures`() async throws {
        let fixture = InteractorHarness.makeTestSubject(rounds: [[.thinking("Hm"), .text("Hello")]])

        let events = try await InteractorHarness.events(fixture.subject.run(InteractorHarness.turn()))

        #expect(events == [.thinking("Hm"), .text("Hello")])
    }

    // MARK: Kept with each attempt

    @Test func `each attempt at a reply keeps its own figures, whichever is shown`() {
        let slow = ReplyStatistics(outputTokens: 10, generationSeconds: 5)
        let first = Message(role: .assistant, text: "First.", thinking: "Hm").keeping(slow)

        let second = first.startingNewVersion().updating(text: "Second.")
        let finished = second.keeping(Self.full)

        #expect(first.thinking == "Hm")
        #expect(second.statistics == nil)
        #expect(finished.allVersions.map(\.statistics) == [slow, Self.full])
        #expect(finished.showingVersion(0).statistics == slow)
        #expect(finished.showingVersion(0).allVersions.map(\.statistics) == [slow, Self.full])
        #expect(finished.updating(text: "Second, longer.").statistics == Self.full)
        #expect(finished.summarising("Earlier.").statistics == Self.full)
    }

    // MARK: Saved and synced

    @Test func `the figures are saved with a message and its other attempts, and old data reads without any`() throws {
        let reply = Message(role: .assistant, text: "Second.", otherVersions: [ReplyVersion(text: "First.", statistics: Self.full)], versionIndex: 1)
            .keeping(ReplyStatistics(outputTokens: 7))
        let plain = Message(role: .assistant, text: "Plain.")
        let old = """
        {"id":"\(UUID().uuidString)","role":"assistant","text":"Second.","createdAt":0,
         "otherVersions":[{"text":"First.","thinking":"","sources":[]}],"versionIndex":1}
        """

        let back = try JSONDecoder().decode(Message.self, from: try JSONEncoder().encode(reply))
        let read = try JSONDecoder().decode(Message.self, from: Data(old.utf8))

        #expect(back == reply)
        #expect(back.allVersions.map(\.statistics) == [Self.full, ReplyStatistics(outputTokens: 7)])
        #expect(read.allVersions.map(\.statistics) == [nil, nil])
        #expect(String(bytes: try JSONEncoder().encode(plain), encoding: .utf8)?.contains("statistics") == false)
    }

    @Test func `the figures go to the wire as statistics and back, and a reply without any writes none`() throws {
        let reply = Message(role: .assistant, text: "Second.", otherVersions: [ReplyVersion(text: "First.", statistics: Self.full)], versionIndex: 1)
            .keeping(ReplyStatistics(outputTokens: 7, generationSeconds: 0.5))

        let json = try SyncWire.json(from: MessageDTO(from: reply)).objectValue ?? [:]
        let back = try Message(from: try SyncWire.decode(MessageDTO.self, from: .object(json)))
        let plain = try SyncWire.json(from: MessageDTO(from: Message(role: .assistant, text: "Plain."))).objectValue ?? [:]

        #expect(json["statistics"]?.objectValue?["outputTokens"] == .integer(7))
        #expect(json["statistics"]?.objectValue?["promptTokens"] == nil)
        #expect(json["otherVersions"]?.arrayValue?.first?.objectValue?["statistics"]?.objectValue?["promptTokens"] == .integer(1204))
        #expect(back.allVersions.map(\.statistics) == reply.allVersions.map(\.statistics))
        #expect(plain["statistics"] == nil)
    }
}
