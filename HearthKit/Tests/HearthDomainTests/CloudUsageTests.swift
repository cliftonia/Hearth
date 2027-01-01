import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// What the cloud service says of the plan, in the app's own terms, and how often it is asked.
@MainActor
struct CloudUsageTests {
    /// What a Keychain that cannot be read throws.
    private struct KeychainLocked: Error {}

    private func balance(_ json: String) throws -> CloudBalanceDTO {
        try JSONDecoder().decode(CloudBalanceDTO.self, from: Data(json.utf8))
    }

    private func week(_ json: String) throws -> CloudUsageDTO {
        try JSONDecoder().decode(CloudUsageDTO.self, from: Data(json.utf8))
    }

    // MARK: Mapping

    @Test func `session and weekly limits are told as how much is used`() throws {
        let usage = CloudUsage(
            balance: try balance("""
            {"included": {"session": {"remaining_percent": 96, "resets_at": "2026-11-23T13:30:00Z"},
                          "weekly": {"remaining_percent": 30.4, "resets_at": "2026-11-24T08:00:00.000Z"}},
             "purchased": {"balance_usd": 0}}
            """),
            week: nil
        )

        #expect(usage.session == CloudUsage.Limit(usedPercent: 4, resetsAt: Date(timeIntervalSince1970: 1_795_440_600)))
        #expect(usage.weekly == CloudUsage.Limit(usedPercent: 70, resetsAt: Date(timeIntervalSince1970: 1_795_507_200)))
        #expect(usage.allowance == nil)
        #expect(usage.purchasedUsd == 0)
        #expect(usage.week == nil)
        #expect(usage.mostUsedPercent == 70)
    }

    @Test func `an allowance in money is told with how much of it is used`() throws {
        let usage = CloudUsage(
            balance: try balance("""
            {"included": {"balance_usd": 15, "allowance_usd": 20, "period": {"from": "2026-11-01T00:00:00Z", "until": "2026-12-01T00:00:00Z"}},
             "purchased": {"balance_usd": 12.5}}
            """),
            week: try week("""
            {"range": "7d", "buckets": [],
             "totals": {"request_count": 40, "usage_usd": 1.25, "input_tokens": 1000, "cached_input_tokens": 10, "output_tokens": 500}}
            """)
        )

        #expect(usage.allowance?.usedPercent == 25)
        #expect(usage.allowance?.resetsAt != nil)
        #expect(usage.purchasedUsd == 12.5)
        #expect(usage.week == CloudUsage.Week(requestCount: 40, tokenCount: 1500, costUsd: 1.25))
        #expect(usage.mostUsedPercent == 25)
    }

    @Test func `an answer with nothing in it tells of no limit`() throws {
        let usage = CloudUsage(balance: try balance("{}"), week: nil)

        #expect(usage == CloudUsage())
        #expect(usage.mostUsedPercent == nil)
        #expect(CloudUsage(balance: nil, week: try week("{}")) == CloudUsage())
    }

    @Test func `a moment the service wrote oddly is left out, not guessed`() {
        #expect(CloudUsage.moment(nil) == nil)
        #expect(CloudUsage.moment("tomorrow") == nil)
        #expect(CloudUsage.moment("2026-11-23T13:30:00+00:00") == Date(timeIntervalSince1970: 1_795_440_600))
        #expect(CloudUsage.moment("2026-11-23T13:30:00.250Z") == Date(timeIntervalSince1970: 1_795_440_600.25))
    }

    @Test func `a limit stays between nothing and all of it`() throws {
        #expect(CloudUsage.Limit(usedPercent: 140).usedPercent == 100)
        #expect(CloudUsage.Limit(usedPercent: -3).usedPercent == 0)
        #expect(CloudUsage.Allowance(remainingUsd: 5, totalUsd: 0).usedPercent == 0)
        #expect(CloudUsage.Allowance(remainingUsd: -5, totalUsd: 20).usedPercent == 100)
        #expect(CloudUsage.Allowance(remainingUsd: 25, totalUsd: 20).usedPercent == 0)
        // The service says how much is left, and may say more than all of it or less than none.
        let json = #"{"included": {"session": {"remaining_percent": -20}, "weekly": {"remaining_percent": 130}}}"#
        let usage = CloudUsage(balance: try balance(json), week: nil)
        #expect(usage.session?.usedPercent == 100)
        #expect(usage.weekly?.usedPercent == 0)
    }

    @Test func `the fullest limit is the one shown`() {
        let usage = CloudUsage(
            session: CloudUsage.Limit(usedPercent: 4),
            weekly: CloudUsage.Limit(usedPercent: 70),
            allowance: CloudUsage.Allowance(remainingUsd: 1, totalUsd: 20)
        )

        #expect(usage.mostUsedPercent == 95)
        #expect((usage.mostUsedPercent ?? 0) >= CloudUsage.nearlySpentPercent)
    }

    @Test(arguments: [(401, CloudUsageError.keyRefused), (403, .keyRefused), (429, .askedTooOften), (503, .unavailable)])
    func `a refusal is told by what it means`(code: Int, expected: CloudUsageError) {
        #expect(CloudUsageError(from: HTTPError.status(code: code, body: "")) == expected)
    }

    @Test func `any other failure is the service being unavailable`() {
        #expect(CloudUsageError(from: URLError(.notConnectedToInternet)) == .unavailable)
        #expect(CloudUsageError(from: HTTPError.invalidResponse) == .unavailable)
        #expect(CloudUsageError(from: CloudUsageError.keyRefused) == .keyRefused)
    }

    // MARK: The store

    @Test func `without a key nothing is asked`() async {
        let fixture = Fixture(key: nil)

        await fixture.subject.refresh()
        await fixture.subject.refresh(byUser: true)

        #expect(!fixture.subject.hasKey)
        #expect(fixture.subject.failure == .noKey)
        #expect(fixture.askedCount == 0)
        #expect(!fixture.subject.isLoading)
    }

    @Test func `a key that is saved is known of from the start, and nothing is asked for it`() {
        let fixture = Fixture()

        #expect(fixture.subject.hasKey)
        #expect(fixture.askedCount == 0)
    }

    @Test func `a key that cannot be read counts as none`() async {
        let fixture = Fixture()
        fixture.failsReading.value = true

        await fixture.subject.refresh()

        #expect(!fixture.subject.hasKey)
        #expect(fixture.subject.failure == .noKey)
        #expect(fixture.askedCount == 0)
    }

    @Test func `the service is asked once and then left to rest`() async {
        let fixture = Fixture()
        let subject = fixture.subject

        await subject.refresh()
        await subject.refresh()
        #expect(subject.usage?.session?.usedPercent == 4)
        #expect(subject.checkedAt == fixture.clock)
        #expect(fixture.usedKeys.value == ["key"])

        // Even the user's own asking waits a little.
        fixture.clock += CloudUsageStore.shortRest - 1
        await subject.refresh(byUser: true)
        #expect(fixture.askedCount == 1)

        fixture.clock += 2
        await subject.refresh()
        #expect(fixture.askedCount == 1)
        await subject.refresh(byUser: true)
        #expect(fixture.askedCount == 2)

        fixture.clock += CloudUsageStore.rest - 1
        await subject.refresh()
        #expect(fixture.askedCount == 2)
        fixture.clock += 2
        await subject.refresh()
        #expect(fixture.askedCount == 3)
        #expect(!subject.isLoading)
    }

    @Test func `a failure is kept beside what was last learned`() async {
        let fixture = Fixture()
        let subject = fixture.subject
        await subject.refresh()
        let checkedAt = subject.checkedAt

        fixture.failure.value = .keyRefused
        fixture.clock += CloudUsageStore.rest + 1
        await subject.refresh()

        #expect(subject.failure == .keyRefused)
        #expect(subject.usage != nil)
        #expect(subject.checkedAt == checkedAt)
        #expect(!subject.isLoading)

        // An answer after a failure clears it.
        fixture.failure.value = nil
        fixture.clock += CloudUsageStore.rest + 1
        await subject.refresh()
        #expect(subject.failure == nil)
    }

    @Test func `a new key is trimmed and kept and may be asked with at once`() async throws {
        let fixture = Fixture(key: "old")
        let subject = fixture.subject
        await subject.refresh()

        try subject.saveKey("  fresh\n")

        #expect(fixture.key.value == "fresh")
        #expect(subject.hasKey)
        // What was learned with the old key is forgotten, and the new one need not wait its turn.
        #expect(subject.usage == nil)
        await subject.refresh()
        #expect(fixture.usedKeys.value == ["old", "fresh"])
    }

    @Test func `an answer about an earlier key is dropped, and the new key is asked with at once`() async throws {
        let fixture = Fixture(key: "old")
        fixture.heldKey.value = "old"
        let subject = fixture.subject
        let earlier = Task { await subject.refresh() }
        for await _ in fixture.waiting { break }
        #expect(subject.isLoading)

        try subject.saveKey("fresh")
        await subject.refresh(byUser: true)
        #expect(fixture.usedKeys.value == ["old", "fresh"])
        #expect(subject.usage?.session?.usedPercent == 4)

        // The service now refuses the earlier key; that says nothing of the new one.
        fixture.releaseHeld.finish()
        await earlier.value
        #expect(subject.failure == nil)
        #expect(subject.usage?.session?.usedPercent == 4)
        #expect(!subject.isLoading)
    }

    @Test func `an asking that is called off is no failure, and does not make the next one wait`() async {
        let fixture = Fixture()
        fixture.heldKey.value = "key"
        let subject = fixture.subject
        let calledOff = Task { await subject.refresh() }
        for await _ in fixture.waiting { break }

        calledOff.cancel()
        await calledOff.value
        #expect(subject.failure == nil)
        #expect(!subject.isLoading)

        fixture.heldKey.value = nil
        await subject.refresh()
        #expect(fixture.askedCount == 2)
        #expect(subject.usage != nil)
    }

    @Test func `a count of tokens too large to hold does not bring the app down`() throws {
        let usage = CloudUsage(balance: nil, week: try week(#"{"totals": {"input_tokens": 9223372036854775807, "output_tokens": 5}}"#))

        #expect(usage.week?.tokenCount == .max)
    }

    @Test func `an empty key is not kept`() throws {
        let fixture = Fixture(key: nil)

        try fixture.subject.saveKey("  \n")

        #expect(fixture.key.value == nil)
        #expect(!fixture.subject.hasKey)
    }

    @Test func `removing the key forgets what was learned with it`() async throws {
        let fixture = Fixture()
        let subject = fixture.subject
        await subject.refresh()

        try subject.removeKey()

        #expect(fixture.key.value == nil)
        #expect(!subject.hasKey)
        #expect(subject.usage == nil)
        #expect(subject.checkedAt == nil)
        #expect(subject.failure == nil)
    }
}

extension CloudUsageTests {
    /// The store over a pretend service and a pretend Keychain, with a clock the test moves and a count of askings.
    @MainActor
    final class Fixture {
        let key: Box<String?>
        let failure = Box<CloudUsageError?>(nil)
        let failsReading = Box(false)
        let usedKeys = Box<[String]>([])
        /// The key whose asking gets no answer until `release` is finished, and a word each time one begins to wait.
        let heldKey = Box<String?>(nil)
        let (waiting, didBeginWaiting) = AsyncStream.makeStream(of: Void.self)
        let (release, releaseHeld) = AsyncStream.makeStream(of: Void.self)
        var clock = Date(timeIntervalSince1970: 1_000_000)
        private(set) lazy var subject = CloudUsageStore(provider: provider) { self.clock }

        init(key: String? = "key") {
            self.key = Box(key)
        }

        var askedCount: Int { usedKeys.value.count }

        private var provider: CloudUsageProvider {
            let key = key
            let failure = failure
            let failsReading = failsReading
            let usedKeys = usedKeys
            let heldKey = heldKey
            let didBeginWaiting = didBeginWaiting
            let release = release
            return CloudUsageProvider(
                fetch: { used in
                    usedKeys.update { $0.append(used) }
                    if used == heldKey.value {
                        didBeginWaiting.yield()
                        for await _ in release {}
                        throw Task.isCancelled ? CancellationError() : CloudUsageError.keyRefused
                    }
                    if let failure = failure.value {
                        throw failure
                    }
                    return CloudUsage(session: CloudUsage.Limit(usedPercent: 4))
                },
                readKey: {
                    if failsReading.value {
                        throw KeychainLocked()
                    }
                    return key.value
                },
                writeKey: { key.value = $0 }
            )
        }
    }
}
