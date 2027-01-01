import Foundation
import HearthDomain
@testable import HearthUI
import os
import Testing

/// What the cloud providers' pages do when something typed is refused or a key cannot be read, and what they say
/// of where a chat's words go.
@MainActor
struct SettingsCloudSafetyTests {
    /// A made-up key, long enough to stand for a real one.
    private static let secret = "sk-made-up-for-tests-0000wxyz"

    @Test func `a custom provider typed with a key that is refused is not saved at all`() async throws {
        let provider = CloudProviderDataProvider.inMemory()
        let store = CloudProviderStore(provider: provider)
        let fixture = SettingsPresenterTests.Fixture(cloud: store)
        let subject = fixture.makeTestSubject()
        subject.openCloudProviderAction(.custom)
        subject.viewModel.customProviderName = "Mine"
        subject.viewModel.customProviderAddress = "https://example.com/v1"

        subject.viewModel.providerKeyDraft = "two words"
        await subject.saveCloudProviderAction(.custom)

        #expect(subject.viewModel.providerCheck == .failed(Strings.cloudProviderInvalidKey))
        #expect(store.custom == nil && provider.loadCustom() == nil)
        #expect(subject.cloudProviderStatus(.custom) == Strings.cloudProviderNotSetUp)
        #expect(fixture.chatServerChangeCount == 0)

        subject.viewModel.providerKeyDraft = Self.secret
        await subject.saveCloudProviderAction(.custom)
        #expect(store.custom?.name == "Mine")
        #expect(try provider.keys.read(.custom)?.revealed == Self.secret)
    }

    @Test func `a key that cannot be read is said to be so, not that there is none`() throws {
        let isLocked = OSAllocatedUnfairLock(initialState: false)
        let keys = CloudKeyVault.inMemory()
        let vault = CloudKeyVault(
            read: { kind in
                if isLocked.withLock({ $0 }) {
                    throw PresenterFixtures.Unreachable()
                }
                return try keys.read(kind)
            },
            write: { try keys.write($0, $1) },
            remove: { try keys.remove($0) }
        )
        let provider = CloudProviderDataProvider(keys: vault, loadCustom: { nil }, saveCustom: { _ in }, transport: { _ in .unavailable })
        let store = CloudProviderStore(provider: provider)
        try store.saveKey(Self.secret, for: .gemini)
        let subject = SettingsPresenterTests.Fixture(cloud: store).makeTestSubject()

        isLocked.withLock { $0 = true }
        store.rereadKeys()
        #expect(subject.cloudProviderStatus(.gemini) == Strings.cloudProviderKeyUnreadable)
        #expect(subject.cloudProviderFailure(.gemini) == Strings.cloudFailureKeyUnreadable)
        #expect(subject.cloudProviderStatus(.openAI) == Strings.cloudProviderKeyUnreadable)

        isLocked.withLock { $0 = false }
        store.rereadKeys()
        #expect(subject.cloudProviderStatus(.gemini) == "Key saved ••••wxyz")
        #expect(subject.cloudProviderStatus(.openAI) == Strings.cloudProviderNoKey)
    }

    @Test func `the page says all that a chat with a cloud model sends, and where the side requests go`() {
        let footer = Strings.cloudProvidersFooter
        let sent = [
            "messages", "instructions", "profile", "memories", "persona", "attached files and pictures", "project files", "search results",
            "research notes"
        ]

        #expect(sent.allSatisfy(footer.contains))
        #expect(footer.contains("go to your own chat server when one is set"))
    }
}
