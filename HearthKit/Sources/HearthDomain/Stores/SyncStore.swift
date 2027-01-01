import Foundation
import HearthCore
import Observation
import os

/// Sync's settings, how the last sync went, and the journal it keeps: shared by the sync page in the settings and by
/// whatever runs the syncs. None of it is ever synced.
@MainActor
@Observable
public final class SyncStore {
    public private(set) var settings: SyncSettings
    /// Whether an access token is saved. The token itself is read from the Keychain only when it is sent.
    public private(set) var hasToken: Bool
    public private(set) var isSyncing = false
    /// Why the last sync did not finish; `nil` after one that did.
    public private(set) var failure: SyncFailureKind?
    public private(set) var journal: SyncJournal

    /// When the last sync finished.
    public var lastSyncedAt: Date? { journal.lastSyncedAt }

    private let provider: SyncStoreProvider
    private let clock: @MainActor () -> Date
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    private let logger = Logger(for: SyncStore.self)

    /// Reads the settings and the journal at once, so that a change made at launch is recorded in the journal
    /// that is already there.
    ///
    /// - Parameter defaultHubAddress: The hub the page offers until the user saves one of their own. It only fills in
    ///   the address; sync stays off until it is turned on.
    public init(provider: SyncStoreProvider, defaultHubAddress: String = "", clock: @escaping @MainActor () -> Date = { Date() }) {
        self.provider = provider
        self.clock = clock
        let saved: SyncSettings? = Self.decoded(provider.loadSettings(), named: "sync settings")
        self.settings = saved ?? SyncSettings(hubAddress: defaultHubAddress)
        self.hasToken = ((try? provider.readToken()) ?? nil) != nil
        self.journal = Self.decoded(provider.loadJournal(), named: "sync journal") ?? SyncJournal()
    }

    /// What was saved, read back; `nil` when nothing was saved, or when it cannot be read, which is logged, since
    /// the store then starts afresh.
    private static func decoded<Value: Decodable>(_ data: Data?, named name: String) -> Value? {
        guard let data else {
            return nil
        }
        do {
            return try JSONDecoder().decode(Value.self, from: data)
        } catch {
            Logger(for: SyncStore.self).error("The saved \(name, privacy: .public) could not be read; starting afresh")
            return nil
        }
    }

    // MARK: Settings

    /// Keeps new settings. Pointing at another hub, or at none, forgets what was known of the last one, its token
    /// included: a token is only ever sent to the hub it was saved for, so the user enters one again for the new hub.
    public func update(_ settings: SyncSettings) {
        if settings.hubURL != self.settings.hubURL {
            journal.forgetHub()
            failure = nil
            persistJournal()
            forgetToken()
        }
        self.settings = settings
        provider.saveSettings(try? JSONEncoder().encode(settings))
    }

    /// The access token, read from the Keychain; `nil` when none is saved or it cannot be read. A token that was to
    /// be forgotten and could not be is not given out: forgetting it is tried again, and the answer is `nil`.
    public func token() -> String? {
        if journal.isTokenStale == true {
            forgetToken()
            return nil
        }
        do {
            return try provider.readToken()
        } catch {
            logger.error("Reading the hub token failed")
            return nil
        }
    }

    /// Keeps a new access token, or forgets it with `nil` or an empty one.
    public func setToken(_ token: String?) throws {
        let token = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        try provider.writeToken(token?.isEmpty == false ? token : nil)
        hasToken = token?.isEmpty == false
        markTokenStale(false)
    }

    /// Forgets the saved token. A failure is logged, and the page goes on showing that a token is saved; the token
    /// is held back from then on, so that it is not sent to a hub it was not saved for.
    private func forgetToken() {
        do {
            try provider.writeToken(nil)
            hasToken = false
            markTokenStale(false)
        } catch {
            markTokenStale(true)
            logger.error("Forgetting the hub token failed")
        }
    }

    /// Notes in the journal whether the saved token is one to hold back, so that the note outlives the app.
    private func markTokenStale(_ isStale: Bool) {
        guard (journal.isTokenStale == true) != isStale else {
            return
        }
        journal.isTokenStale = isStale ? true : nil
        persistJournal()
    }

    // MARK: Changes made here

    /// Notes a change made on this device. A deletion is kept as a tombstone until the hub takes it.
    public func record(_ change: SyncLocalChangeKind) {
        switch change {
        case .changed:
            break
        case .deleted(let key, let date):
            journal.tombstones[key] = SyncStamp(date: date, writer: journal.installID)
            journal.unknownFields[key] = nil
            clearTooLarge(key)
            persistJournal()
        }
    }

    // MARK: Running a sync

    /// The items found too large for the hub, each at the version that was. Kept in the journal
    /// (`SyncJournal.refused`), so that after the app is opened again an item the hub refused is not built and
    /// sent once more until it has changed.
    public var tooLarge: [SyncItemKey: SyncStamp] {
        journal.refused ?? [:]
    }

    /// Notes that an item is too large for the hub at the given version, and so is kept on this device only.
    /// The note is written with the journal, as the sync that found it ends.
    public func markTooLarge(_ key: SyncItemKey, at stamp: SyncStamp) {
        guard journal.refused?[key] != stamp || journal.keptHere?.contains(key) != true else {
            return
        }
        journal.refused = (journal.refused ?? [:]).merging([key: stamp]) { _, new in new }
        journal.keptHere = (journal.keptHere ?? []).union([key])
    }

    /// Forgets that an item was too large, as once the hub has taken it or it was deleted here.
    public func clearTooLarge(_ key: SyncItemKey) {
        journal.refused?[key] = nil
        if journal.refused?.isEmpty == true {
            journal.refused = nil
        }
        journal.keptHere?.remove(key)
        if journal.keptHere?.isEmpty == true {
            journal.keptHere = nil
        }
    }

    /// Whether an item is kept on this device only, having been too large for the hub when it was last sent,
    /// in this run of the app or an earlier one. The copy here of such an item is never replaced or deleted by
    /// what the hub holds of it.
    public func isKeptHere(_ key: SyncItemKey) -> Bool {
        journal.refused?[key] != nil || journal.keptHere?.contains(key) == true
    }

    /// Changes the journal in memory; `persistJournal()` writes it.
    public func updateJournal(_ change: (inout SyncJournal) -> Void) {
        change(&journal)
    }

    /// Writes the journal as it now stands. Writes happen one after another, in the order they were asked for.
    public func persistJournal() {
        let data = try? JSONEncoder().encode(journal)
        let previous = saveTask
        let provider = provider
        let logger = logger
        saveTask = Task {
            await previous?.value
            do {
                try await provider.saveJournal(data)
            } catch {
                logger.error("Saving the sync journal failed")
            }
        }
    }

    /// Waits until every write asked for so far is done.
    public func flush() async {
        await saveTask?.value
    }

    public func syncDidBegin() {
        isSyncing = true
    }

    /// Records how a sync ended: finished, with nothing wrong or with some items too large, or failed.
    public func syncDidEnd(failure: SyncFailureKind?, finished: Bool) {
        isSyncing = false
        self.failure = failure
        if finished {
            journal.lastSyncedAt = clock()
        }
        persistJournal()
    }

    // MARK: Erasing

    /// Turns sync off and forgets everything about it on this device: the hub's address, the token, and the
    /// journal, deletions not yet sent included. Nothing is sent to the hub.
    public func reset() async {
        settings = SyncSettings()
        provider.saveSettings(nil)
        forgetToken()
        hasToken = false
        failure = nil
        isSyncing = false
        journal = SyncJournal()
        await flush()
        do {
            try await provider.saveJournal(nil)
        } catch {
            logger.error("Removing the sync journal failed")
        }
    }
}
