import Foundation
@testable import HearthData
import os
import Testing

/// How a picture is waited for when the server stops answering for a moment, or for good. No request leaves the
/// test: a stand-in answers in the picture server's place.
@Suite(.serialized)
struct ImageServiceTests {
    private static let baseURL = URL(string: "https://pictures.invalid")
    private static let finished = #"{"job": {"outputs": {"9": {"images": [{"filename": "a.png", "subfolder": "", "type": "output"}]}}}}"#

    /// - Parameter unansweredLooks: How many of the first looks at the job's record fail before one is answered.
    private func makeTestSubject(unansweredLooks: Int) -> ImageService {
        PictureStandIn.state.withLock { $0 = PictureStandIn.State(unansweredLooks: unansweredLooks, history: Self.finished) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PictureStandIn.self]
        return ImageService(session: URLSession(configuration: configuration))
    }

    private func render(with subject: ImageService) async throws -> Data {
        let job = ImageJobDTO.create(engine: try #require(ImageEngineDTO.allCases.first), prompt: "A lighthouse", width: 64, height: 64)
        return try await subject.render(baseURL: try #require(Self.baseURL), job: job)
    }

    @Test func `one look that gets no answer does not lose the picture`() async throws {
        let subject = makeTestSubject(unansweredLooks: 1)

        let picture = try await render(with: subject)

        #expect(picture == Data("picture".utf8))
        #expect(PictureStandIn.state.withLock { $0.posted } == ["/prompt"])
    }

    @Test func `a server that stops answering ends the wait, and the job is taken off it`() async throws {
        let subject = makeTestSubject(unansweredLooks: .max)

        await #expect(throws: URLError.self) {
            try await render(with: subject)
        }

        #expect(PictureStandIn.state.withLock { $0.posted } == ["/prompt", "/queue", "/interrupt"])
    }
}

/// Answers every request in the picture server's place: it takes one job, named `job`, reports it as running, and
/// keeps the paths posted to.
private final class PictureStandIn: URLProtocol, @unchecked Sendable {
    struct State: Sendable {
        var unansweredLooks = 0
        var history = "{}"
        var posted: [String] = []
    }

    static let state = OSAllocatedUnfairLock(initialState: State())

    override static func canInit(with request: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil),
              let body = Self.answer(to: request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    /// The body to answer with; `nil` for a look at the job's record that is to go unanswered.
    private static func answer(to request: URLRequest) -> Data? {
        let path = request.url?.path ?? ""
        return state.withLock { state in
            if request.httpMethod == "POST" {
                state.posted.append(path)
                return Data(#"{"prompt_id": "job"}"#.utf8)
            }
            if path.hasPrefix("/history/") {
                guard state.unansweredLooks == 0 else {
                    state.unansweredLooks -= 1
                    return nil
                }
                return Data(state.history.utf8)
            }
            if path == "/queue" {
                return Data(#"{"queue_running": [[0, "job", {}, {}, []]], "queue_pending": []}"#.utf8)
            }
            return Data("picture".utf8)
        }
    }
}
