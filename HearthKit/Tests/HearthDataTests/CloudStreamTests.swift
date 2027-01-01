import Foundation
import HearthCore
@testable import HearthData
import Testing

/// How the bytes of a streamed reply are told into lines, and what is made of an answer that was no stream at all.
/// No request leaves the test: a stand-in answers in the service's place.
@Suite(.serialized)
struct CloudStreamTests {
    private static let host = "cloud-stream.invalid"

    private var endpoint: ChatEndpoint {
        get throws {
            ChatEndpoint(baseURL: try #require(URL(string: "https://cloud-stream.invalid/v1")), key: APIKey("sk-made-up-for-tests-0000wxyz"))
        }
    }

    private func makeTestSubject(_ answers: ProviderStandIn.Answer...) -> OpenAIChatService {
        ProviderStandIn.prepare(host: Self.host, answers)
        return OpenAIChatService(session: ProviderStandIn.session())
    }

    private var request: OpenAIChatRequestDTO {
        OpenAIChatRequestDTO(model: "gpt-x", messages: [OpenAIMessageDTO(role: "user", text: "Hello")])
    }

    private func lines(of text: String) throws -> [String] {
        var buffer = ServerSentLineBuffer()
        var lines = try Array(text.utf8).compactMap { try buffer.append($0) }
        if let last = buffer.finish() {
            lines.append(last)
        }
        return lines
    }

    @Test func `a line ends at a line feed and nowhere else, and loses the carriage return before it`() throws {
        #expect(try lines(of: "one\ntwo\r\n\nthree") == ["one", "two", "", "three"])
        #expect(try lines(of: "a\u{2028}b\u{2029}c\u{0085}d\u{000B}e\u{000C}f\rg\n") == ["a\u{2028}b\u{2029}c\u{0085}d\u{000B}e\u{000C}f\rg"])
        #expect(try lines(of: "").isEmpty)
    }

    @Test func `a line longer than about a megabyte is refused`() throws {
        var buffer = ServerSentLineBuffer()
        for _ in 0..<ServerSentLineBuffer.maximumLength {
            #expect(try buffer.append(0x61) == nil)
        }

        #expect(throws: HTTPError.invalidResponse) { try buffer.append(0x61) }
    }

    @Test func `a line separator inside the words of a reply does not break the reply`() async throws {
        let words = "one\u{2028}two\u{2029}three\u{0085}four"
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: [
            "data: {\"choices\":[{\"delta\":{\"content\":\"\(words)\"}}]}\n\n", "data: [DONE]\n\n"
        ]))

        let chunks = try await collected(subject.streamChat(endpoint: try endpoint, request: request))

        #expect(chunks.compactMap { $0.choices?.first?.delta?.content } == [words])
    }

    @Test func `an answer with no line feed in it is given up, not read without end`() async throws {
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: [String(repeating: "a", count: ServerSentLineBuffer.maximumLength + 1)]))

        await #expect(throws: HTTPError.invalidResponse) {
            try await collected(subject.streamChat(endpoint: try endpoint, request: request))
        }
    }

    @Test(arguments: [
        #"{"id":"x","choices":[{"message":{"role":"assistant","content":"Hello"}}]}"#, "<html><body>Sign in</body></html>", ""
    ])
    func `an answer that is not a stream of events is a failure, not an empty reply`(body: String) async throws {
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: body.isEmpty ? [] : [body]))

        await #expect(throws: HTTPError.invalidResponse) {
            try await collected(subject.streamChat(endpoint: try endpoint, request: request))
        }
    }

    @Test func `a stream that ends without the line that says so is still read to its end`() async throws {
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: [#"data: {"choices":[{"delta":{"content":"Hel"}}]}"#]))

        let chunks = try await collected(subject.streamChat(endpoint: try endpoint, request: request))

        #expect(chunks.compactMap { $0.choices?.first?.delta?.content } == ["Hel"])
    }

    @Test func `the list of models says which of them must think, and any other use of the field is passed over`() async throws {
        let list = #"{"data":[{"id":"a/must","reasoning":{"mandatory":true}},{"id":"a/may","reasoning":{"mandatory":false}},"#
            + #"{"id":"b/odd","reasoning":"yes"},{"id":"b/plain"}]}"#
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: [list]))

        let models = try await subject.fetchModels(endpoint: try endpoint)

        #expect(models.map(\.id) == ["a/must", "a/may", "b/odd", "b/plain"])
        #expect(models.map { $0.reasoning?.mandatory } == [true, false, nil, nil])
    }
}
