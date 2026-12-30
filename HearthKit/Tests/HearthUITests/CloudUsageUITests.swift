import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// How the usage sheet words what the cloud service said, when the chat's bar shows the ring, and the key for asking
/// on the servers page: keeping it, forgetting it, and what is said beneath it.
@MainActor
struct CloudUsageUITests {
    /// Monday 23 November 2026, 00:00 UTC.
    private static let now = Date(timeIntervalSince1970: 1_795_392_000)
    private static let minute: TimeInterval = 60
    private static let hour: TimeInterval = 3600
    private static let utc = TimeZone(identifier: "UTC") ?? .gmt
    private static let cloudModel = ChatModel(id: ChatModel.ID("sample:cloud"), isCloud: true)

    private let wording = UsageWording.fixed(locale: Locale(identifier: "en_GB"), timeZone: CloudUsageUITests.utc, uses24Hour: true)
    private let american = UsageWording.fixed(locale: Locale(identifier: "en_US"), timeZone: CloudUsageUITests.utc, uses24Hour: false)

    // MARK: The wording

    @Test func `a reset within a day is told by its time alone`() {
        #expect(wording.reset(Self.now + 13 * Self.hour + 30 * Self.minute, now: Self.now) == .at(time: "13:30"))
        #expect(wording.reset(Self.now + 24 * Self.hour - Self.minute, now: Self.now) == .at(time: "23:59"))
    }

    @Test func `a reset within a week is told by its day and time`() {
        #expect(wording.reset(Self.now + 32 * Self.hour, now: Self.now) == .on(day: "Tue 08:00"))
        #expect(wording.reset(Self.now + 24 * Self.hour, now: Self.now) == .on(day: "Tue 00:00"))
    }

    @Test func `a reset further off is told by its date`() {
        #expect(wording.reset(Self.now + 8 * 24 * Self.hour, now: Self.now) == .on(day: "1 Dec"))
        #expect(wording.reset(Self.now + 7 * 24 * Self.hour, now: Self.now) == .on(day: "30 Nov"))
    }

    @Test func `a reset that is unknown or past is not told at all`() {
        #expect(wording.reset(nil, now: Self.now) == nil)
        #expect(wording.reset(Self.now - Self.minute, now: Self.now) == nil)
        #expect(wording.reset(Self.now, now: Self.now) == nil)
    }

    @Test func `a twelve-hour clock is written as one`() {
        #expect(american.reset(Self.now + 13 * Self.hour + 30 * Self.minute, now: Self.now) == .at(time: "1:30 PM"))
    }

    @Test(arguments: [(70, "70%"), (0, "0%"), (100, "100%")])
    func `how much is used is told as a percentage`(percent: Int, expected: String) {
        #expect(wording.percent(percent) == expected)
    }

    @Test func `money is told in dollars`() {
        #expect(american.money(0) == "$0.00")
        #expect(american.money(12.5) == "$12.50")
    }

    @Test(arguments: [(412, "412"), (1_860_000, "1.9M"), (1500, "1.5K"), (0, "0"), (2_000_000_000, "2B")])
    func `a large count is shortened`(number: Int, expected: String) {
        #expect(american.count(number) == expected)
    }

    @Test func `the status says why the service could not be asked`() {
        #expect(wording.status(isLoading: true, failure: .keyRefused, checkedAt: nil) == .checking)
        #expect(wording.status(isLoading: false, failure: .keyRefused, checkedAt: Self.now) == .failed(.keyRefused))
        #expect(wording.status(isLoading: false, failure: nil, checkedAt: Self.now) == .updated(time: "00:00"))
        #expect(wording.status(isLoading: false, failure: nil, checkedAt: nil) == .notChecked)
    }

    @Test(arguments: [CloudUsageError.noKey, .keyRefused, .askedTooOften, .unavailable])
    func `every failure has words of its own`(failure: CloudUsageError) {
        #expect(!failure.words.isEmpty)
        #expect(UsageStatusKind.failed(failure).words == failure.words)
    }

    // MARK: The ring

    private func chat(model: ChatModel?, cloud: CloudUsageFixture) -> ChatPresenter {
        let subject = PresenterFixtures.chatPresenter(cloudUsageStore: CloudUsageStore(provider: cloud.provider))
        subject.viewModel.selectedModel = model
        return subject
    }

    @Test(arguments: [(true, "key", true), (true, nil, false), (false, "key", false)])
    func `the ring shows only for a cloud model with a key saved`(isCloud: Bool, key: String?, isShown: Bool) {
        let subject = chat(model: ChatModel(id: ChatModel.ID("sample"), isCloud: isCloud), cloud: CloudUsageFixture(key: key))

        #expect(subject.showsCloudUsage == isShown)
    }

    @Test func `no ring is shown before a model is chosen`() {
        #expect(!chat(model: nil, cloud: CloudUsageFixture(key: "key")).showsCloudUsage)
    }

    @Test func `nothing is asked of the service while the ring is not shown`() async {
        let cloud = CloudUsageFixture(key: "key")
        let subject = chat(model: ChatModel(id: ChatModel.ID("local")), cloud: cloud)

        await subject.refreshUsageAction()
        await subject.refreshUsageAction(byUser: true)

        #expect(cloud.askedCount == 0)
    }

    @Test func `opening the sheet asks the service how much is used`() async {
        let cloud = CloudUsageFixture(key: "key", usage: CloudUsage(weekly: CloudUsage.Limit(usedPercent: 70)))
        let subject = chat(model: Self.cloudModel, cloud: cloud)

        await subject.usageAction()

        #expect(subject.viewModel.isUsagePresented)
        #expect(subject.cloudUsageStore.usage?.mostUsedPercent == 70)
        #expect(cloud.askedCount == 1)
    }

    @Test func `no ring is shown while pictures are being made`() {
        let subject = chat(model: Self.cloudModel, cloud: CloudUsageFixture(key: "key"))

        subject.viewModel.isPictureMode = true

        #expect(!subject.showsCloudUsage)
    }

    @Test func `the ring follows the model chosen`() {
        let subject = chat(model: Self.cloudModel, cloud: CloudUsageFixture(key: "key"))
        #expect(subject.showsCloudUsage)

        subject.viewModel.selectedModel = ChatModel(id: ChatModel.ID("local"))

        #expect(!subject.showsCloudUsage)
    }

    // MARK: The key in the settings

    @Test func `a key is trimmed, kept, tried at once, and never stays in the form`() async {
        let fixture = SettingsPresenterTests.Fixture()
        let subject = fixture.makeTestSubject()
        await subject.loadAction()
        #expect(subject.cloudKeyStatus == .idle)

        subject.viewModel.cloudKeyDraft = "  throwaway-value \n"
        await subject.saveCloudKeyAction()

        #expect(fixture.cloud.key == "throwaway-value")
        #expect(subject.viewModel.cloudKeyDraft.isEmpty)
        #expect(fixture.cloudUsageStore.hasKey)
        #expect(fixture.cloud.askedCount == 1)
        #expect(subject.cloudKeyStatus == .works)
        #expect(fixture.announcements.last == Strings.cloudKeyWorks)

        // Opening the settings again reads nothing of the key into them.
        await subject.loadAction()
        #expect(subject.viewModel.cloudKeyDraft.isEmpty)
    }

    @Test func `a key the service refuses is kept, and said to be refused`() async {
        let fixture = SettingsPresenterTests.Fixture()
        let subject = fixture.makeTestSubject()
        fixture.cloud.state.withLock { $0.failure = .keyRefused }

        subject.viewModel.cloudKeyDraft = "wrong-value"
        await subject.saveCloudKeyAction()

        #expect(fixture.cloud.key == "wrong-value")
        #expect(subject.cloudKeyStatus == .failed(.keyRefused))
        #expect(fixture.announcements.last == Strings.usageFailedKeyRefused)
    }

    @Test func `an empty key is not kept and nothing is asked`() async {
        let fixture = SettingsPresenterTests.Fixture()
        let subject = fixture.makeTestSubject()

        subject.viewModel.cloudKeyDraft = "   "
        await subject.saveCloudKeyAction()

        #expect(fixture.cloud.key == nil)
        #expect(fixture.cloud.askedCount == 0)
        #expect(subject.cloudKeyStatus == .idle)
    }

    @Test func `a key that cannot be kept says so, stays in the form, and is not tried`() async {
        let fixture = SettingsPresenterTests.Fixture()
        let subject = fixture.makeTestSubject()
        fixture.cloud.state.withLock { $0.failsKey = true }

        subject.viewModel.cloudKeyDraft = "throwaway-value"
        await subject.saveCloudKeyAction()

        #expect(fixture.cloud.key == nil)
        #expect(subject.viewModel.cloudKeyDraft == "throwaway-value")
        #expect(fixture.cloud.askedCount == 0)
        #expect(subject.cloudKeyStatus == .saveFailed)
        #expect(subject.viewModel.cloudKeyError == Strings.cloudKeyFailed)
    }

    @Test func `removing the key forgets it and what was learned with it`() async {
        let fixture = SettingsPresenterTests.Fixture()
        let subject = fixture.makeTestSubject()
        subject.viewModel.cloudKeyDraft = "throwaway-value"
        await subject.saveCloudKeyAction()

        subject.removeCloudKeyAction()

        #expect(fixture.cloud.key == nil)
        #expect(!fixture.cloudUsageStore.hasKey)
        #expect(fixture.cloudUsageStore.usage == nil)
        #expect(subject.cloudKeyStatus == .idle)
    }

    @Test func `what is said beneath the key follows how the asking went`() {
        typealias State = SettingsPresenter.CloudKeyState
        let status = SettingsPresenter.cloudKeyStatus(hasSaveFailed:state:)

        #expect(status(true, State(hasKey: true, isLoading: true, failure: nil, hasUsage: true)) == .saveFailed)
        #expect(status(false, State(hasKey: false, isLoading: false, failure: .noKey, hasUsage: false)) == .idle)
        #expect(status(false, State(hasKey: true, isLoading: true, failure: .unavailable, hasUsage: true)) == .checking)
        #expect(status(false, State(hasKey: true, isLoading: false, failure: .askedTooOften, hasUsage: true)) == .failed(.askedTooOften))
        #expect(status(false, State(hasKey: true, isLoading: false, failure: nil, hasUsage: true)) == .works)
        #expect(status(false, State(hasKey: true, isLoading: false, failure: nil, hasUsage: false)) == .idle)
    }
}
