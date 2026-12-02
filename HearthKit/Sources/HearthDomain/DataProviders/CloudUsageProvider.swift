import Foundation
import HearthData

/// How the domain learns how much of the cloud plan is used, and where it keeps the key that lets it ask.
public struct CloudUsageProvider: Sendable {
    /// Asks the service with the given key. A failure is thrown as a `CloudUsageError`.
    public let fetch: @Sendable (String) async throws -> CloudUsage
    public let readKey: @Sendable () throws -> String?
    /// Keeps the key, or forgets it when given `nil`.
    public let writeKey: @Sendable (String?) throws -> Void

    public init(
        fetch: @escaping @Sendable (String) async throws -> CloudUsage,
        readKey: @escaping @Sendable () throws -> String?,
        writeKey: @escaping @Sendable (String?) throws -> Void
    ) {
        self.fetch = fetch
        self.readKey = readKey
        self.writeKey = writeKey
    }
}

public extension CloudUsageProvider {
    /// The service itself, and the key in the Keychain, on this device only.
    static func live(
        service: CloudUsageService = CloudUsageService(),
        keychain: KeychainService = KeychainService(service: "Hearth.cloud", account: "usageKey")
    ) -> CloudUsageProvider {
        CloudUsageProvider(
            fetch: { key in
                do {
                    async let balance = service.balance(key: key)
                    // The week's totals are an extra: the limits are still shown when they cannot be had.
                    async let week = try? service.weekUsage(key: key)
                    return CloudUsage(balance: try await balance, week: await week)
                } catch {
                    // An asking that was called off is not a failure of the service.
                    if Task.isCancelled {
                        throw CancellationError()
                    }
                    throw CloudUsageError(from: error)
                }
            },
            readKey: { try keychain.read() },
            writeKey: { key in
                if let key {
                    try keychain.write(key)
                } else {
                    try keychain.delete()
                }
            }
        )
    }
}
