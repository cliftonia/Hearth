import Foundation
@testable import HearthData
import os

/// Answers in a cloud provider's place, so that no request leaves a test. Each suite uses a host of its own, and
/// what is answered and what was asked are kept by host, so suites that run side by side do not meet.
final class ProviderStandIn: URLProtocol, @unchecked Sendable {
    /// One answer: its status, and its body in the pieces it is to arrive in.
    struct Answer: Sendable {
        var status = 200
        var pieces: [String] = []
        /// Leaves the answer unfinished after its pieces, as a reply still being written.
        var holdsOpen = false
    }

    /// What a host is to answer, in turn, and what it has been asked.
    struct State: Sendable {
        var answers: [Answer] = []
        var asked: [URLRequest] = []
        var bodies: [Data] = []
        var stopCount = 0
    }

    private static let states = OSAllocatedUnfairLock<[String: State]>(initialState: [:])

    /// A session whose every request is answered here, set up otherwise as the one cloud providers are reached with.
    static func session() -> URLSession {
        .cloud(protocolClasses: [ProviderStandIn.self])
    }

    /// Sets what the host answers: each request takes the next answer, and the last one repeats.
    static func prepare(host: String, _ answers: [Answer]) {
        states.withLock { $0[host] = State(answers: answers) }
    }

    static func state(host: String) -> State {
        states.withLock { $0[host] ?? State() }
    }

    /// The body of the request at the given place, as text.
    static func body(host: String, at index: Int = 0) -> String {
        String(decoding: state(host: host).bodies[index], as: UTF8.self)
    }

    override static func canInit(with request: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let request = request
        let host = request.url?.host() ?? ""
        let answer = Self.states.withLock { states -> Answer in
            var state = states[host] ?? State()
            state.asked.append(request)
            state.bodies.append(Self.body(of: request))
            let answer = state.answers.count > 1 ? state.answers.removeFirst() : (state.answers.first ?? Answer())
            states[host] = state
            return answer
        }
        // With its kind given, the answer is handed on as it arrives and not held back to be looked at first.
        let headers = ["Content-Type": "text/event-stream"]
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: headers) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for piece in answer.pieces {
            client?.urlProtocol(self, didLoad: Data(piece.utf8))
        }
        if !answer.holdsOpen {
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {
        let host = request.url?.host() ?? ""
        Self.states.withLock { $0[host]?.stopCount += 1 }
    }

    /// A request's body, which reaches a stand-in as a stream.
    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else {
            return Data()
        }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 {
                break
            }
            data.append(buffer, count: count)
        }
        return data
    }
}

/// Every event of a stream, collected once it has ended.
func collected<Event: Sendable>(_ stream: AsyncThrowingStream<Event, any Error>) async throws -> [Event] {
    var events: [Event] = []
    for try await event in stream {
        events.append(event)
    }
    return events
}
