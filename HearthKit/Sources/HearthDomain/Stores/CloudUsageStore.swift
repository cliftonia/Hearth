import Foundation
import HearthCore
import Observation
import os

/// How much of the cloud plan is used, shared by the chat's bar, the usage sheet and the settings.
@MainActor
@Observable
public final class CloudUsageStore {
    /// The service allows few askings a minute, so it is asked no more often than this unless the user asks.
    public static let rest: TimeInterval = 60
    /// Even the user's own asking waits this long, since each asking is two requests.
    public static let shortRest: TimeInterval = 15

    public private(set) var usage: CloudUsage?
    /// Whether a key is saved on this device. The key itself is never held here.
    public private(set) var hasKey: Bool
    public private(set) var isLoading = false
    /// Why the last asking failed, if it did.
    public private(set) var failure: CloudUsageError?
    /// When the service last answered.
    public private(set) var checkedAt: Date?

    private let provider: CloudUsageProvider
    private let clock: @MainActor () -> Date
    @ObservationIgnored private var askedAt: Date?
    /// Counts the keys kept and forgotten, so that an answer to an asking made with an earlier key is told apart
    /// and dropped.
    @ObservationIgnored private var keyChangeCount = 0
    private let logger = Logger(for: CloudUsageStore.self)

    /// Looks at once whether a key is saved.
    ///
    /// - Parameter clock: The time now; a test may hand in a clock of its own.
    public init(provider: CloudUsageProvider, clock: @escaping @MainActor () -> Date = { Date() }) {
        self.provider = provider
        self.clock = clock
        self.hasKey = false
        self.hasKey = readKeyQuietly() != nil
    }

    /// Asks the service how much is used. An asking soon after the last one is skipped; one the user made
    /// themselves has a shorter wait. Without a key nothing is asked.
    public func refresh(byUser: Bool = false) async {
        guard !isLoading else {
            return
        }
        let rest = byUser ? Self.shortRest : Self.rest
        if let askedAt, clock().timeIntervalSince(askedAt) < rest {
            return
        }
        guard let key = readKeyQuietly() else {
            hasKey = false
            usage = nil
            failure = .noKey
            return
        }
        hasKey = true
        askedAt = clock()
        isLoading = true
        let asking = keyChangeCount
        let answer: Result<CloudUsage, any Error>
        do {
            answer = .success(try await provider.fetch(key))
        } catch {
            answer = .failure(error)
        }
        // The key was changed or forgotten meanwhile: this answer is about a key no longer kept.
        guard asking == keyChangeCount else {
            return
        }
        isLoading = false
        switch answer {
        case .success(let learned):
            usage = learned
            failure = nil
            checkedAt = clock()
        case .failure(is CancellationError):
            // Whoever asked has gone before any answer came, so the next asking need not wait its turn.
            askedAt = nil
        case .failure(let error):
            failure = CloudUsageError(from: error)
            // Never the key, nor what the service said of it.
            logger.error("Asking about the cloud plan failed")
        }
    }

    /// Keeps the key on this device, trimmed, and forgets what was learned with any earlier one. An empty key is
    /// not kept. A failure to keep it is thrown.
    public func saveKey(_ key: String) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return
        }
        try provider.writeKey(trimmed)
        hasKey = true
        forget()
    }

    /// Forgets the key and everything learned with it. A failure to forget it is thrown.
    public func removeKey() throws {
        try provider.writeKey(nil)
        hasKey = false
        forget()
    }

    private func forget() {
        usage = nil
        failure = nil
        checkedAt = nil
        askedAt = nil
        // An asking still under way was made with the earlier key: it no longer counts, and its answer is dropped.
        keyChangeCount += 1
        isLoading = false
    }

    /// The saved key; `nil` when there is none, it is empty, or it cannot be read.
    private func readKeyQuietly() -> String? {
        do {
            guard let key = try provider.readKey(), !key.isEmpty else {
                return nil
            }
            return key
        } catch {
            logger.error("Reading the cloud usage key failed")
            return nil
        }
    }
}
