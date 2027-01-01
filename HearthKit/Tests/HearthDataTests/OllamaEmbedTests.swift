import Foundation
@testable import HearthData
import Testing

/// What the chat server is asked for the vectors of texts, and how its answers and refusals are read. No request
/// leaves the test: a stand-in answers in the server's place.
@Suite(.serialized)
struct OllamaEmbedTests {
    private static let host = "embed.invalid"

    private func makeTestSubject(_ answer: ProviderStandIn.Answer) -> OllamaService {
        ProviderStandIn.prepare(host: Self.host, [answer])
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ProviderStandIn.self]
        return OllamaService(session: URLSession(configuration: configuration))
    }

    private var baseURL: URL {
        get throws { try #require(URL(string: "https://\(Self.host)")) }
    }

    @Test func `the texts are sent together with the model's name, and a vector comes back for each`() async throws {
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: [#"{"model":"made-up-embedder","embeddings":[[0.5,-1],[0,2.25]],"total_duration":5}"#]))

        let vectors = try await subject.embed(baseURL: try baseURL, model: "made-up-embedder", input: ["first text", "second text"])

        let asked = try #require(ProviderStandIn.state(host: Self.host).asked.first)
        #expect(asked.httpMethod == "POST")
        #expect(asked.url?.absoluteString == "https://embed.invalid/api/embed")
        #expect(asked.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try #require(try JSONSerialization.jsonObject(with: ProviderStandIn.state(host: Self.host).bodies[0]) as? [String: Any])
        #expect(body["model"] as? String == "made-up-embedder")
        #expect(body["input"] as? [String] == ["first text", "second text"])
        #expect(body.count == 2)
        #expect(vectors == [[0.5, -1], [0, 2.25]])
    }

    @Test func `a refusal is thrown with its status`() async throws {
        let subject = makeTestSubject(ProviderStandIn.Answer(status: 404, pieces: [#"{"error":"model not found"}"#]))

        await #expect(throws: HTTPError.status(code: 404, body: #"{"error":"model not found"}"#)) {
            try await subject.embed(baseURL: try baseURL, model: "made-up-embedder", input: ["a text"])
        }
    }

    @Test func `an answer with another number of vectors than texts is no answer`() async throws {
        let subject = makeTestSubject(ProviderStandIn.Answer(pieces: [#"{"embeddings":[[1,0]]}"#]))

        await #expect(throws: HTTPError.invalidResponse) {
            try await subject.embed(baseURL: try baseURL, model: "made-up-embedder", input: ["one", "two"])
        }
    }
}
