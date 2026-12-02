import Foundation
@testable import HearthData
import os
import Testing

/// What is asked of the cloud service about the plan, and how its answers and refusals are read. No request leaves
/// the test: a stand-in answers in the service's place.
@Suite(.serialized)
struct CloudUsageServiceTests {
    private static let baseURL = URL(string: "https://cloud.invalid")

    private func makeTestSubject(status: Int, body: String) -> CloudUsageService {
        CloudStandIn.state.withLock { $0 = CloudStandIn.State(status: status, body: body) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CloudStandIn.self]
        return CloudUsageService(session: URLSession(configuration: configuration), baseURL: Self.baseURL)
    }

    @Test func `the balance is asked for with the key as a bearer and read from the answer`() async throws {
        let subject = makeTestSubject(status: 200, body: """
        {"included": {"balance_usd": 15, "allowance_usd": 20, "period": {"from": "2026-11-01T00:00:00Z", "until": "2026-12-01T00:00:00Z"},
                      "session": {"remaining_percent": 96, "resets_at": "2026-11-23T13:30:00Z"}, "weekly": {"remaining_percent": 30.4}},
         "purchased": {"balance_usd": 12.5}, "something_new": true}
        """)

        let balance = try await subject.balance(key: "throwaway-value")

        let asked = try #require(CloudStandIn.state.withLock { $0.asked })
        #expect(asked.httpMethod == "GET")
        #expect(asked.url?.absoluteString == "https://cloud.invalid/api/balance")
        #expect(asked.value(forHTTPHeaderField: "Authorization") == "Bearer throwaway-value")
        #expect(balance.included?.balanceUsd == 15)
        #expect(balance.included?.allowanceUsd == 20)
        #expect(balance.included?.period?.until == "2026-12-01T00:00:00Z")
        #expect(balance.included?.session == CloudLimitDTO(remainingPercent: 96, resetsAt: "2026-11-23T13:30:00Z"))
        #expect(balance.included?.weekly == CloudLimitDTO(remainingPercent: 30.4))
        #expect(balance.purchased?.balanceUsd == 12.5)
    }

    @Test func `the week's usage is asked for over seven days, and only its totals are read`() async throws {
        let subject = makeTestSubject(status: 200, body: """
        {"range": "7d", "buckets": [], "totals": {"request_count": 40, "usage_usd": 1.25, "input_tokens": 1000, "output_tokens": 500}}
        """)

        let usage = try await subject.weekUsage(key: "throwaway-value")

        let asked = try #require(CloudStandIn.state.withLock { $0.asked })
        #expect(asked.url?.absoluteString == "https://cloud.invalid/api/usage?range=7d")
        #expect(asked.value(forHTTPHeaderField: "Authorization") == "Bearer throwaway-value")
        #expect(usage.totals == CloudUsageTotalsDTO(requestCount: 40, usageUsd: 1.25, inputTokens: 1000, outputTokens: 500))
    }

    @Test(arguments: [401, 403, 429, 503])
    func `a refusal is thrown with its status`(status: Int) async {
        let subject = makeTestSubject(status: status, body: "no")

        await #expect(throws: HTTPError.status(code: status, body: "no")) {
            try await subject.balance(key: "throwaway-value")
        }
    }

    @Test func `an answer of another shape is thrown, not guessed at`() async {
        let subject = makeTestSubject(status: 200, body: "<html>")

        await #expect(throws: DecodingError.self) {
            try await subject.balance(key: "throwaway-value")
        }
    }
}

/// Answers every request in the cloud service's place, with what the test set, and keeps the request it was sent.
private final class CloudStandIn: URLProtocol, @unchecked Sendable {
    struct State: Sendable {
        var status = 200
        var body = ""
        var asked: URLRequest?
    }

    static let state = OSAllocatedUnfairLock(initialState: State())

    override static func canInit(with request: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let request = request
        let answer = Self.state.withLock { state in
            state.asked = request
            return state
        }
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
