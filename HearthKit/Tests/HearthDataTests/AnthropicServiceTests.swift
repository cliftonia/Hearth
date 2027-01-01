import Foundation
import HearthCore
@testable import HearthData
import Testing

/// What is sent to Anthropic's Messages API, and how its stream of events and its refusals are read. No request
/// leaves the test: a stand-in answers in the API's place.
@Suite(.serialized)
struct AnthropicServiceTests {
    private static let host = "anthropic.invalid"
    /// A made-up key, long enough to stand for a real one.
    private static let secret = "sk-ant-made-up-for-tests-0000wxyz"

    private func endpoint() throws -> ChatEndpoint {
        ChatEndpoint(baseURL: try #require(URL(string: "https://anthropic.invalid")), key: APIKey(Self.secret))
    }

    private func makeTestSubject(_ answers: ProviderStandIn.Answer...) -> AnthropicService {
        ProviderStandIn.prepare(host: Self.host, answers)
        return AnthropicService(session: ProviderStandIn.session())
    }

    private var request: AnthropicMessagesRequestDTO {
        AnthropicMessagesRequestDTO(
            model: "model-x",
            maxTokens: 4096,
            system: "Be brief.",
            messages: [AnthropicMessageDTO(role: "user", content: [.imageJPEG(base64: "QUJD"), .text("What is this?")])],
            thinking: .adaptive,
            effort: "high"
        )
    }

    @Test func `the models are asked for page by page, with the key in its own header and nowhere else`() async throws {
        let first = #"{"data":[{"id":"model-x","display_name":"X","max_input_tokens":200000,"max_tokens":64000,"#
            + #""capabilities":{"image_input":{"supported":true},"#
            + #""thinking":{"supported":true,"types":{"adaptive":{"supported":true},"enabled":{"supported":false}}},"#
            + #""effort":{"supported":true,"low":{"supported":true},"high":{"supported":true}}}}],"has_more":true,"last_id":"model-x"}"#
        let subject = makeTestSubject(
            ProviderStandIn.Answer(pieces: [first]),
            ProviderStandIn.Answer(pieces: [#"{"data":[{"id":"model-y","capabilities":null}],"has_more":false,"last_id":"model-y"}"#])
        )

        let models = try await subject.fetchModels(endpoint: try endpoint())

        let asked = ProviderStandIn.state(host: Self.host).asked
        #expect(asked.map(\.url?.absoluteString) == [
            "https://anthropic.invalid/v1/models?limit=1000",
            "https://anthropic.invalid/v1/models?limit=1000&after_id=model-x"
        ])
        #expect(asked.first?.httpMethod == "GET")
        #expect(asked.first?.value(forHTTPHeaderField: "x-api-key") == Self.secret)
        #expect(asked.first?.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(asked.first?.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(asked.first?.allHTTPHeaderFields?.filter { $0.value.contains(Self.secret) }.count == 1)
        #expect(models.map(\.id) == ["model-x", "model-y"])
        #expect(models.first?.maxInputTokens == 200_000 && models.first?.maxTokens == 64_000)
        #expect(models.first?.capabilities?.thinking?.types?.adaptive?.supported == true)
        #expect(models.first?.capabilities?.effort?.high?.supported == true && models.first?.capabilities?.effort?.medium == nil)
        #expect(models.last?.capabilities == nil)
    }

    @Test func `a reply is asked for as a stream, the instructions apart and the picture as a block`() async throws {
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: ["event: message_stop\ndata: {\"type\":\"message_stop\"}\n\n"]))

        _ = try await collected(subject.streamMessages(endpoint: try endpoint(), request: request))

        let asked = try #require(ProviderStandIn.state(host: Self.host).asked.first)
        let body = ProviderStandIn.body(host: Self.host)
        let json = try #require(try JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
        let content = try #require((json["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])
        let source = try #require(content.first?["source"] as? [String: String])
        #expect(asked.httpMethod == "POST")
        #expect(asked.url?.absoluteString == "https://anthropic.invalid/v1/messages")
        #expect(asked.value(forHTTPHeaderField: "x-api-key") == Self.secret)
        #expect(asked.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(asked.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(json["model"] as? String == "model-x")
        #expect(json["max_tokens"] as? Int == 4096)
        #expect(json["stream"] as? Bool == true)
        #expect(json["system"] as? String == "Be brief.")
        #expect(json["thinking"] as? [String: String] == ["type": "adaptive", "display": "summarized"])
        #expect(json["output_config"] as? [String: String] == ["effort": "high"])
        #expect(source == ["type": "base64", "media_type": "image/jpeg", "data": "QUJD"])
        #expect(content.last?["text"] as? String == "What is this?")
        #expect(!body.contains(Self.secret))
    }

    @Test func `the events of a reply are read though their lines arrive in pieces, past pings and kinds not known`() async throws {
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: [
            "event: message_start\ndata: {\"type\":\"message_start\",\"message\":{\"id\":\"m\",\"usage\":{\"input_tokens\":25,\"output_tokens\":1}}}\n\n",
            "event: ping\ndata: {\"type\": \"ping\"}\n\n",
            "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"thinking_del",
            "ta\",\"thinking\":\"Let me \"}}\n\n",
            "event: content_block_delta\n",
            "data: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"signature_delta\",\"signature\":\"abc\"}}\n\n",
            "event: something_new\ndata: {\"type\":\"something_new\",\"value\":[1,2]}\n\n",
            "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":1,\"delta\":{\"type\":\"text_delta\",\"text\":\"Hello\"}}\n\n",
            "event: message_delta\ndata: {\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"end_turn\"},\"usage\":{\"output_tokens\":15}}\n\n",
            "event: message_stop\ndata: {\"type\":\"message_stop\"}\n\n"
        ]))

        let events = try await collected(subject.streamMessages(endpoint: try endpoint(), request: request))

        #expect(events.map(\.type) == [
            "message_start", "ping", "content_block_delta", "content_block_delta", "something_new", "content_block_delta", "message_delta", "message_stop"
        ])
        #expect(events.first?.message?.usage?.promptTokens == 25)
        #expect(events.compactMap { $0.delta?.thinking } == ["Let me "])
        #expect(events.compactMap { $0.delta?.text } == ["Hello"])
        #expect(events.compactMap { $0.usage?.outputTokens } == [15])
    }

    @Test func `an error event in the middle of a reply ends it, with the status its kind stands for`() async throws {
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: [
            "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"Hel\"}}\n\n",
            "event: error\ndata: {\"type\":\"error\",\"error\":{\"type\":\"overloaded_error\",\"message\":\"Overloaded\"}}\n\n",
            "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"never read\"}}\n\n"
        ]))
        var texts: [String] = []

        await #expect(throws: HTTPError.status(code: 529, body: "Overloaded")) {
            for try await event in subject.streamMessages(endpoint: try endpoint(), request: request) {
                texts += [event.delta?.text].compactMap(\.self)
            }
        }

        #expect(texts == ["Hel"])
    }

    @Test(arguments: [(401, "authentication_error", "invalid x-api-key"), (429, "rate_limit_error", "Slow down"), (404, "not_found_error", "model: model-x")])
    func `a refusal is thrown with its status and the API's own message`(status: Int, kind: String, message: String) async throws {
        let body = #"{"type":"error","error":{"type":"\#(kind)","message":"\#(message)"},"request_id":"req_1"}"#
        let subject = makeTestSubject(ProviderStandIn.Answer(status: status, pieces: [body]))

        await #expect(throws: HTTPError.status(code: status, body: message)) {
            try await collected(subject.streamMessages(endpoint: try endpoint(), request: request))
        }
    }
}
