import Foundation
import HearthCore
import HearthData
import os

/// Where the keys for the cloud providers are kept: one for each, and nowhere but here.
public struct CloudKeyVault: Sendable {
    /// The provider's key; `nil` when none is kept.
    public let read: @Sendable (CloudProviderKind) throws -> APIKey?
    /// Keeps the key, replacing any kept before.
    public let write: @Sendable (CloudProviderKind, APIKey) throws -> Void
    /// Forgets the provider's key. Forgetting one that is not kept is not an error.
    public let remove: @Sendable (CloudProviderKind) throws -> Void

    public init(
        read: @escaping @Sendable (CloudProviderKind) throws -> APIKey?,
        write: @escaping @Sendable (CloudProviderKind, APIKey) throws -> Void,
        remove: @escaping @Sendable (CloudProviderKind) throws -> Void
    ) {
        self.read = read
        self.write = write
        self.remove = remove
    }

    /// Forgets every provider's key. Each is tried even if another fails; the first failure is thrown afterwards.
    public func removeAll() throws {
        var failure: (any Error)?
        for provider in CloudProviderKind.allCases {
            do {
                try remove(provider)
            } catch {
                failure = failure ?? error
            }
        }
        if let failure {
            throw failure
        }
    }
}

public extension CloudKeyVault {
    /// The Keychain, one item for each provider: readable on this device only, and never carried to another by
    /// iCloud Keychain or a backup.
    static func live(service: String = "Hearth.cloudProviders") -> CloudKeyVault {
        let keychain: @Sendable (CloudProviderKind) -> KeychainService = { KeychainService(service: service, account: $0.rawValue) }
        return CloudKeyVault(
            read: { try keychain($0).read().flatMap(APIKey.init) },
            write: { try keychain($0).write($1.revealed) },
            remove: { try keychain($0).delete() }
        )
    }

    /// Keys held in memory only, for tests and for previews.
    static func inMemory() -> CloudKeyVault {
        let keys = OSAllocatedUnfairLock<[CloudProviderKind: APIKey]>(initialState: [:])
        return CloudKeyVault(
            read: { provider in keys.withLock { $0[provider] } },
            write: { provider, key in keys.withLock { $0[provider] = key } },
            remove: { provider in keys.withLock { $0[provider] = nil } }
        )
    }
}
