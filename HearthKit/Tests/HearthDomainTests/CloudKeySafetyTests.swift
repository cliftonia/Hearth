import Foundation
import HearthCore
import HearthData
@testable import HearthDomain
import os
import Testing

/// What keeps a cloud provider's key from being used where it was not saved for: after the app is installed
/// again, at another address, or while the Keychain will not give it up.
@MainActor
struct CloudKeySafetyTests {
    /// What a Keychain that is locked throws.
    private struct Locked: Error {}

    /// Keys held in memory behind a lock a test can close, and a mark of whether the app has run before.
    private final class Fixture: Sendable {
        let keys = CloudKeyVault.inMemory()
        let isLocked = OSAllocatedUnfairLock(initialState: false)
        let isFresh = OSAllocatedUnfairLock(initialState: false)
        let custom = OSAllocatedUnfairLock<CustomProvider?>(initialState: nil)

        var provider: CloudProviderDataProvider {
            let keys = keys
            let isLocked = isLocked
            let isFresh = isFresh
            let custom = custom
            let check: @Sendable () throws -> Void = {
                if isLocked.withLock({ $0 }) {
                    throw Locked()
                }
            }
            let vault = CloudKeyVault(
                read: { kind in
                    try check()
                    return try keys.read(kind)
                },
                write: { kind, key in
                    try check()
                    try keys.write(kind, key)
                },
                remove: { kind in
                    try check()
                    try keys.remove(kind)
                }
            )
            return CloudProviderDataProvider(
                keys: vault,
                loadCustom: { custom.withLock { $0 } },
                saveCustom: { saved in custom.withLock { $0 = saved } },
                transport: { _ in .unavailable },
                install: CloudInstallMarker(isFresh: { isFresh.withLock { $0 } }, settle: { isFresh.withLock { $0 = false } })
            )
        }
    }

    private static let secret = "sk-made-up-for-tests-0000wxyz"

    @Test func `an app just installed forgets the keys an earlier install left in the Keychain`() throws {
        let fixture = Fixture()
        try fixture.keys.write(.openAI, try #require(APIKey(Self.secret)))
        try fixture.keys.write(.custom, try #require(APIKey(Self.secret)))
        fixture.isFresh.withLock { $0 = true }

        let subject = CloudProviderStore(provider: fixture.provider)

        #expect(try CloudProviderKind.allCases.allSatisfy { try fixture.keys.read($0) == nil })
        #expect(!subject.hasProvider && subject.status(of: .openAI).keyHint == nil)
        // Once is enough: a key saved afterwards is this install's own, and is kept.
        try subject.saveKey(Self.secret, for: .openAI)
        #expect(CloudProviderStore(provider: fixture.provider).status(of: .openAI).keyHint == "wxyz")
    }

    @Test func `keys that cannot be forgotten on the first launch are forgotten when they next can be`() throws {
        let fixture = Fixture()
        try fixture.keys.write(.gemini, try #require(APIKey(Self.secret)))
        fixture.isFresh.withLock { $0 = true }
        fixture.isLocked.withLock { $0 = true }
        let subject = CloudProviderStore(provider: fixture.provider)
        #expect(try fixture.keys.read(.gemini) != nil)

        fixture.isLocked.withLock { $0 = false }
        subject.rereadKeys()

        #expect(try fixture.keys.read(.gemini) == nil)
        #expect(!subject.isSetUp(.gemini))
    }

    @Test func `a key found when the custom provider is first set up is not kept for its address`() throws {
        let fixture = Fixture()
        // Left behind with no address beside it, so nothing says where it was meant for.
        try fixture.keys.write(.custom, try #require(APIKey(Self.secret)))
        let subject = CloudProviderStore(provider: fixture.provider)

        try subject.saveCustom(name: "Mine", address: "https://elsewhere.example/v1")

        #expect(try fixture.keys.read(.custom) == nil)
        #expect(subject.status(of: .custom).keyHint == nil)
        #expect(try fixture.provider.endpoint(for: .custom).key == nil)
    }

    @Test func `the custom provider is saved with its key or not at all`() throws {
        let fixture = Fixture()
        let subject = CloudProviderStore(provider: fixture.provider)

        #expect(throws: CloudProviderError.invalidKey) {
            try subject.saveCustom(name: "Mine", address: "https://example.com/v1", key: "two words")
        }
        #expect(subject.custom == nil && fixture.provider.loadCustom() == nil)

        try subject.saveCustom(name: "Mine", address: "https://example.com/v1", key: " \(Self.secret) ")
        #expect(subject.custom?.name == "Mine")
        #expect(try fixture.keys.read(.custom)?.revealed == Self.secret)
        #expect(subject.status(of: .custom).keyHint == "wxyz")
    }

    @Test func `a key the Keychain will not give up is an error, not no key, and is read once it can be`() throws {
        let fixture = Fixture()
        try fixture.keys.write(.anthropic, try #require(APIKey(Self.secret)))
        try fixture.keys.write(.custom, try #require(APIKey(Self.secret)))
        fixture.custom.withLock { $0 = CustomProvider(name: "Mine", address: "https://example.com/v1") }
        fixture.isLocked.withLock { $0 = true }

        let subject = CloudProviderStore(provider: fixture.provider)

        #expect(subject.status(of: .anthropic).failure == .cloud(.keyUnreadable))
        #expect(subject.status(of: .anthropic).keyHint == nil)
        // The custom provider is never asked without the key that is saved for it.
        #expect(throws: ChatError.cloud(.keyUnreadable)) { try fixture.provider.endpoint(for: .custom) }
        #expect(throws: ChatError.cloud(.keyUnreadable)) { try fixture.provider.endpoint(for: .anthropic) }

        fixture.isLocked.withLock { $0 = false }
        #expect(subject.rereadKeys())

        #expect(subject.status(of: .anthropic).keyHint == "wxyz" && subject.status(of: .anthropic).failure == nil)
        #expect(try fixture.provider.endpoint(for: .custom).key?.revealed == Self.secret)
        #expect(!subject.rereadKeys())
    }
}
