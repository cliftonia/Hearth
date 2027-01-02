import Foundation
import HearthCore
@testable import HearthData
import os
import Testing

/// What is sent to a service that speaks the OpenAI chat format, and how its streamed replies and its refusals are
/// read. No request leaves the test: a stand-in answers in the service's place.
@Suite(.serialized)
struct OpenAIChatServiceTests {
    private static let host = "openai-compatible.invalid"
    /// A made-up key, long enough to stand for a real one.
    private static let secret = "sk-made-up-for-tests-0000wxyz"

    private func endpoint(_ address: String = "https://openai-compatible.invalid/v1", key: String? = OpenAIChatServiceTests.secret) throws -> ChatEndpoint {
        ChatEndpoint(baseURL: try #require(URL(string: address)), key: key.flatMap(APIKey.init))
    }

    private func makeTestSubject(_ answers: ProviderStandIn.Answer...) -> OpenAIChatService {
        ProviderStandIn.prepare(host: Self.host, answers)
        return OpenAIChatService(session: ProviderStandIn.session())
    }

    private var request: OpenAIChatRequestDTO {
        OpenAIChatRequestDTO(model: "gpt-x", messages: [
            OpenAIMessageDTO(role: "system", text: "Be brief."),
            OpenAIMessageDTO(role: "user", text: "What is this?", imagesBase64: ["QUJD"])
        ])
    }

    @Test func `the models are asked for at the address, with the key as a bearer and nowhere else`() async throws {
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: [#"{"object":"list","data":[{"id":"gpt-x"},{"id":"gpt-y","context_length":8000}]}"#]))

        let models = try await subject.fetchModels(endpoint: try endpoint())

        let asked = try #require(ProviderStandIn.state(host: Self.host).asked.first)
        #expect(asked.httpMethod == "GET")
        #expect(asked.url?.absoluteString == "https://openai-compatible.invalid/v1/models")
        #expect(asked.value(forHTTPHeaderField: "Authorization") == "Bearer \(Self.secret)")
        #expect(asked.allHTTPHeaderFields?.filter { $0.value.contains(Self.secret) }.count == 1)
        #expect(models.map(\.id) == ["gpt-x", "gpt-y"])
        #expect(models.last?.contextLength == 8000)
    }

    @Test func `a reply is asked for as a stream with its token counts, the picture as a data address`() async throws {
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: ["data: [DONE]\n\n"]))

        _ = try await collected(subject.streamChat(endpoint: try endpoint(), request: request))

        let asked = try #require(ProviderStandIn.state(host: Self.host).asked.first)
        let body = ProviderStandIn.body(host: Self.host)
        let json = try #require(try JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
        let messages = try #require(json["messages"] as? [[String: Any]])
        let parts = try #require(messages.last?["content"] as? [[String: Any]])
        #expect(asked.httpMethod == "POST")
        #expect(asked.url?.absoluteString == "https://openai-compatible.invalid/v1/chat/completions")
        #expect(asked.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(asked.value(forHTTPHeaderField: "Authorization") == "Bearer \(Self.secret)")
        #expect(json["model"] as? String == "gpt-x")
        #expect(json["stream"] as? Bool == true)
        #expect((json["stream_options"] as? [String: Any])?["include_usage"] as? Bool == true)
        #expect(json["reasoning"] == nil)
        #expect(messages.first?["content"] as? String == "Be brief.")
        #expect(parts.first?["text"] as? String == "What is this?")
        #expect((parts.last?["image_url"] as? [String: Any])?["url"] as? String == "data:image/jpeg;base64,QUJD")
        #expect(!body.contains(Self.secret))
        #expect(asked.url?.absoluteString.contains(Self.secret) == false)
    }

    @Test func `a service that asks for no key is sent none`() async throws {
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: [#"{"data":[]}"#]))

        _ = try await subject.fetchModels(endpoint: try endpoint(key: nil))

        let asked = try #require(ProviderStandIn.state(host: Self.host).asked.first)
        #expect(asked.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func `nothing is sent to a plain address out on the internet`() async throws {
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: [#"{"data":[]}"#]))
        let plain = try endpoint("http://openai-compatible.invalid/v1")

        await #expect(throws: CloudAddressError.self) { try await subject.fetchModels(endpoint: plain) }
        await #expect(throws: CloudAddressError.self) { try await collected(subject.streamChat(endpoint: plain, request: request)) }

        #expect(ProviderStandIn.state(host: Self.host).asked.isEmpty)
    }

    @Test func `a reply is read whole though its lines arrive in pieces, past comments and up to the line that ends it`() async throws {
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: [
            ": OPENROUTER PROCESSING\n\n",
            #"data: {"choices":[{"delta":{"role":"assistant","reasoning":"Let me "}}]}"# + "\n\ndata: {\"choices\":[{\"delta\":{\"con",
            "tent\":\"Hel\"}}]}\n\n",
            "data: {\"choices\":[{\"delta\":{\"content\":\"lo\"},\"finish_reason\":\"stop\"}],\"usage\":null}\r\n\r\n",
            #"data: {"choices":[],"usage":{"prompt_tokens":12,"completion_tokens":5,"total_tokens":17}}"# + "\n\n",
            "data: [DONE]\n\n",
            #"data: {"choices":[{"delta":{"content":"never read"}}]}"# + "\n\n"
        ]))

        let chunks = try await collected(subject.streamChat(endpoint: try endpoint(), request: request))

        #expect(chunks.compactMap { $0.choices?.first?.delta?.reasoning } == ["Let me "])
        #expect(chunks.compactMap { $0.choices?.first?.delta?.content } == ["Hel", "lo"])
        #expect(chunks.last?.usage == OpenAIUsageDTO(promptTokens: 12, completionTokens: 5))
        #expect(chunks.count == 4)
    }

    @Test func `thinking is read under each of the names services give it`() throws {
        let decoder = JSONDecoder()
        let plain = try decoder.decode(OpenAIDeltaDTO.self, from: Data(#"{"reasoning_content":"thinking"}"#.utf8))
        let details = #"{"content":null,"reasoning_details":[{"type":"reasoning.text","text":"step "},{"text":"two"}]}"#
        let detailed = try decoder.decode(OpenAIDeltaDTO.self, from: Data(details.utf8))
        let both = try decoder.decode(OpenAIDeltaDTO.self, from: Data(#"{"reasoning":"once","reasoning_details":[{"text":"once"}]}"#.utf8))

        #expect(plain.reasoning == "thinking")
        #expect(detailed.reasoning == "step two" && detailed.content == nil)
        #expect(both.reasoning == "once")
    }

    @Test func `a failure reported in the middle of a reply ends it, with the status it gives`() async throws {
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: [
            #"data: {"choices":[{"delta":{"content":"Hel"}}]}"# + "\n\n",
            #"data: {"error":{"code":429,"message":"Rate limited"},"choices":[{"delta":{"content":""},"finish_reason":"error"}]}"# + "\n\n",
            #"data: {"choices":[{"delta":{"content":"never read"}}]}"# + "\n\n"
        ]))
        var texts: [String] = []

        await #expect(throws: HTTPError.status(code: 429, body: "Rate limited")) {
            for try await chunk in subject.streamChat(endpoint: try endpoint(), request: request) {
                texts += chunk.choices?.compactMap { $0.delta?.content } ?? []
            }
        }

        #expect(texts == ["Hel"])
    }

    @Test func `a refusal is thrown with the service's own message, without the key it repeats`() async throws {
        let message = #"{"error":{"message":"Incorrect API key provided: \#(Self.secret).","type":"invalid_request_error","code":"invalid_api_key"}}"#
        let subject = makeTestSubject(ProviderStandIn.Answer(status: 401, pieces: [message]))

        await #expect(throws: HTTPError.status(code: 401, body: "Incorrect API key provided: ….")) {
            try await subject.fetchModels(endpoint: try endpoint())
        }
        await #expect(throws: HTTPError.status(code: 401, body: "Incorrect API key provided: ….")) {
            try await collected(subject.streamChat(endpoint: try endpoint(), request: request))
        }
    }

    @Test(arguments: [
        ("insufficient_quota", "insufficient_quota", 402), ("insufficient_quota", "credit_balance_exhausted", 402),
        ("insufficient_quota", "project_spend_limit_exceeded", 402), ("requests", "rate_limit_exceeded", 429), ("rate_limit_error", "slow_down", 429)
    ])
    func `an account out of credit is told apart from one that asks too often`(type: String, code: String, status: Int) async throws {
        let message = #"{"error":{"message":"No","type":"\#(type)","param":null,"code":"\#(code)"}}"#
        let subject = makeTestSubject(ProviderStandIn.Answer(status: 429, pieces: [message]))

        await #expect(throws: HTTPError.status(code: status, body: "No")) {
            try await collected(subject.streamChat(endpoint: try endpoint(), request: request))
        }
    }

    private func events(_ pieces: String...) async throws -> [OpenAIResponsesEventDTO] {
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: pieces.map { "data: \($0)\n\n" }))
        let body = OpenAIResponsesRequestDTO(model: "gpt-x", input: [
            OpenAIResponsesMessageDTO(role: "user", text: "What is this?", imagesBase64: ["QUJD"])
        ], tools: [OpenAIResponsesToolDTO(from: .webSearch)])
        var events: [OpenAIResponsesEventDTO] = []
        for try await event in subject.streamResponse(endpoint: try endpoint(), request: body) {
            events.append(event)
        }
        return events
    }

    @Test func `a reply through the Responses API is asked for unkept, with its tools, and read event by event`() async throws {
        let read = try await events(
            #"{"type":"response.output_text.delta","delta":"Hi"}"#,
            #"{"type":"response.output_item.done","item":{"type":"function_call","name":"web_search","arguments":"{}"}}"#,
            #"{"type":"response.odd","delta":{"x":1},"item":4}"#,
            #"{"type":"response.completed","response":{"error":null,"usage":{"input_tokens":9,"output_tokens":2}}}"#
        )

        let asked = try #require(ProviderStandIn.state(host: Self.host).asked.first)
        let json = try #require(try JSONSerialization.jsonObject(with: Data(ProviderStandIn.body(host: Self.host).utf8)) as? [String: Any])
        let parts = try #require((json["input"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])
        let tool = try #require((json["tools"] as? [[String: Any]])?.first)
        #expect(asked.url?.path == "/v1/responses")
        #expect(json["store"] as? Bool == false && json["stream"] as? Bool == true)
        #expect(parts.map { $0["type"] as? String } == ["input_text", "input_image"])
        #expect(parts.last?["image_url"] as? String == "data:image/jpeg;base64,QUJD")
        #expect(tool["name"] as? String == "web_search" && tool["strict"] as? Bool == false && tool["parameters"] != nil)
        #expect(read.map(\.delta) == ["Hi", nil, nil, nil])
        #expect(read[1].item == OpenAIResponsesItemDTO(type: "function_call", name: "web_search", arguments: "{}"))
        #expect(read.last?.response?.usage == OpenAIResponsesUsageDTO(inputTokens: 9, outputTokens: 2))
    }

    @Test func `a failure in the middle of a Responses reply is thrown as what it stands for`() async throws {
        await #expect(throws: HTTPError.status(code: 402, body: "No")) {
            try await events(#"{"type":"response.failed","response":{"error":{"code":"insufficient_quota","message":"No"}}}"#)
        }
        await #expect(throws: HTTPError.status(code: 429, body: "Slow")) {
            try await events(#"{"type":"error","code":"rate_limit_exceeded","message":"Slow"}"#)
        }
        await #expect(throws: HTTPError.server(message: "Odd")) {
            try await events(#"{"type":"error","error":{"code":"odd","message":"Odd"}}"#)
        }
    }

    @Test func `stopping a reply being written stops the request`() async throws {
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: [#"data: {"choices":[{"delta":{"content":"Hel"}}]}"# + "\n\n"], holdsOpen: true))
        let stream = subject.streamChat(endpoint: try endpoint(), request: request)
        let receivedCount = OSAllocatedUnfairLock(initialState: 0)
        let reading = Task {
            for try await _ in stream {
                receivedCount.withLock { $0 += 1 }
            }
        }
        for _ in 0..<300 where receivedCount.withLock({ $0 }) == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(receivedCount.withLock { $0 } == 1)
        #expect(ProviderStandIn.state(host: Self.host).stopCount == 0)

        reading.cancel()
        _ = await reading.result

        for _ in 0..<300 where ProviderStandIn.state(host: Self.host).stopCount == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(ProviderStandIn.state(host: Self.host).stopCount == 1)
    }
}
