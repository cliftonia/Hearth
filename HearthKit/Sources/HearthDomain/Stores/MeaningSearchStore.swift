import Foundation
import HearthCore
import Observation
import os

/// Searching the chats by what they mean: whether it can be used, how much of the chats has been read for it, and
/// the reading itself, which goes on in the background a little at a time. Shared by the chat list, which
/// searches, and the settings, which show how the reading stands.
///
/// Nothing is read while it is switched off, while there is no chat server or model to read with, while a reply
/// is being written, or while the device is in Low Power Mode; searching what was read goes on working. Nothing
/// is read either until the saved chats have been (`chatsLoaded`), since a reading lets go of every chat it is not
/// shown, nor while the chat server's address is another than the one last acted on (`isAddressSettled`). A server
/// that does not answer ends the reading without a word; it is taken up again the next time the app comes forward,
/// a search is made, a reply ends or the settings change.
@MainActor
@Observable
public final class MeaningSearchStore {
    /// How long the reading waits before looking again whether a reply is still being written.
    static let pauseDelay: Duration = .seconds(5)

    /// How much of the chats has been read; `nil` until a reading has begun, and once the index is cleared.
    public private(set) var progress: MeaningIndexProgress?
    /// The embedding models the chat server has; `nil` until it has answered, and when it last did not.
    public private(set) var models: [String]?
    /// How many passages of each reference file have been read, for the files of projects too long to give a
    /// model whole; a file not yet begun has no entry.
    public internal(set) var documentProgress: [AttachedDocument.ID: MeaningIndexProgress] = [:]
    /// Whether a reply is being written, when nothing is asked of the server for the index. Set by the coordinator.
    @ObservationIgnored public var isReplyStreaming: @MainActor @Sendable () -> Bool = { false }
    /// Where the projects' reference files are found. Set where the stores are put together.
    @ObservationIgnored public var documents = Documents()

    let interactor: MeaningSearchInteractor
    private let settingsStore: SettingsStore
    private let conversationStore: ConversationStore
    private let fetchModels: @Sendable (URL) async throws -> [String]
    private let sleep: @Sendable (Duration) async throws -> Void
    private let isLowPowerModeEnabled: @Sendable () -> Bool
    /// The reading under way.
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// Where the reading under way has its vectors made.
    @ObservationIgnored private var readingTarget: MeaningSearchInteractor.Target?
    /// Whether a reading was asked for while one was under way, and so is owed once it ends.
    @ObservationIgnored private var isAnotherOwed = false
    /// Whether everything was erased. Nothing is read from then until the settings are next changed, so that the
    /// chats being erased are not read again while the setting that is about to go still says to.
    @ObservationIgnored private(set) var isErased = false
    /// Whether the saved chats have been read. Until they have, the chats look as if there were none, and a reading
    /// would let go of everything read of them before.
    @ObservationIgnored private(set) var hasChats = false
    /// Whether the saved projects have been read. Until they have there look to be no reference files, and a
    /// reading would let go of every passage read before.
    @ObservationIgnored private(set) var hasProjects = false
    /// The chat server's address as it was last acted on: when the settings were read, the settings changed or
    /// the index was cleared; `nil` until the first of those. An address half typed is kept when the app is left
    /// in the middle of it, and may lead to someone else's server, so nothing is sent while the address is another
    /// than this.
    @ObservationIgnored private var addressActedOn: String?

    /// - Parameters:
    ///   - sleep: Waits for the given time, and throws if the wait is cancelled. A test gives its own.
    ///   - isLowPowerModeEnabled: Whether the device is saving its battery, when nothing is read.
    public init(
        provider: MeaningSearchDataProvider,
        settingsStore: SettingsStore,
        conversationStore: ConversationStore,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        isLowPowerModeEnabled: @escaping @Sendable () -> Bool = { ProcessInfo.processInfo.isLowPowerModeEnabled }
    ) {
        interactor = MeaningSearchInteractor(provider: provider)
        fetchModels = provider.fetchModels
        self.settingsStore = settingsStore
        self.conversationStore = conversationStore
        self.sleep = sleep
        self.isLowPowerModeEnabled = isLowPowerModeEnabled
    }

    /// Where the vectors are made, when searching by meaning is on and there is a server and a model of its own to
    /// make them with; `nil` otherwise.
    var target: MeaningSearchInteractor.Target? {
        let settings = settingsStore.settings
        guard settings.isMeaningSearchEnabled, let baseURL = settings.ollamaURL, EmbeddingModelRule.allows(settings.embeddingModel) else {
            return nil
        }
        return MeaningSearchInteractor.Target(baseURL: baseURL, model: settings.embeddingModel)
    }

    /// The chat server's address as it stands, exactly as the server would be asked at it; empty when there is none.
    private var address: String {
        settingsStore.settings.ollamaURL?.absoluteString ?? ""
    }

    /// Whether the chat server's address is the one last acted on, and not one still being typed.
    var isAddressSettled: Bool {
        address == addressActedOn
    }

    /// Whether a reading may begin, or go on to another pass, as things stand.
    private var canRead: Bool {
        hasChats && target != nil && isAddressSettled && !isErased && !isLowPowerModeEnabled()
    }

    // MARK: Reading the chats

    /// Reads the chats that are new or changed into the index, in the background and at low priority. A reading
    /// under way is left to go on, and another follows it for whatever changed meanwhile. Nothing is begun before
    /// the saved chats have been read, while the chat server's address is not the one last acted on, in Low Power
    /// Mode, or once everything has been erased.
    public func refresh() {
        guard canRead else {
            return
        }
        guard reading == nil else {
            isAnotherOwed = true
            return
        }
        reading = Task(priority: .utility) { [weak self] in
            await self?.read()
            self?.readingEnded()
        }
    }

    /// The settings have been read: the chat server's address as it was saved is the one acted on. Nothing is read
    /// yet, which waits for the chats.
    public func settingsLoaded() {
        addressActedOn = address
    }

    /// The saved chats have been read, and from now on those new or changed can be read into the index. Not to be
    /// told when they could not be read: the index would be emptied of chats that are still on the device.
    public func chatsLoaded() {
        hasChats = true
    }

    /// The saved projects have been read, and from now on their reference files can be read into the index of
    /// passages. Not to be told when they could not be read, for the same reason.
    public func projectsLoaded() {
        hasProjects = true
    }

    /// Writes what has been read to its files, if anything has since they were last written, as the app goes out
    /// of sight: it may be ended there without a word, and a long reading would be lost.
    public func saveNow() async {
        await interactor.saveUnsaved()
    }

    /// The reading is over. One asked for meanwhile that it did not get to, as when it was cancelled, begins now.
    private func readingEnded() {
        reading = nil
        if isAnotherOwed {
            isAnotherOwed = false
            refresh()
        }
    }

    /// Waits for the reading under way, if there is one. For tests.
    func waitForReading() async {
        await reading?.value
    }

    /// Reads until nothing more is owed, waiting out a reply that is being written. In Low Power Mode it does not
    /// wait: the reading ends, and the next one asked for goes on from there.
    private func read() async {
        repeat {
            isAnotherOwed = false
            guard let target, canRead else {
                return
            }
            readingTarget = target
            let end = await interactor.update(
                with: conversationStore.conversations,
                target: target,
                isPaused: { [weak self] in await self?.isPaused() ?? true },
                isWanted: { [weak self] in await self?.isRead($0) ?? false },
                onProgress: { [weak self] in await self?.show($0) }
            )
            // The files are read once the chats are: a server that did not answer for those is not asked for these.
            let filesEnd = end == .finished ? await readDocuments(target: target) : end
            if end == .paused || filesEnd == .paused {
                guard !isLowPowerModeEnabled() else {
                    return
                }
                do {
                    try await sleep(Self.pauseDelay)
                } catch {
                    return
                }
                isAnotherOwed = true
            }
        } while isAnotherOwed && !Task.isCancelled
    }

    /// Whether the reading is to wait: a reply is being written, or the device is saving its battery.
    func isPaused() -> Bool {
        isReplyStreaming() || isLowPowerModeEnabled()
    }

    /// Whether a chat is one to read, by the chats as they are now: still there, and not private.
    private func isRead(_ id: Conversation.ID) -> Bool {
        conversationStore.conversation(for: id).map { !$0.isPrivate } ?? false
    }

    /// Shows how the reading stands, unless searching by meaning was switched off or everything erased meanwhile.
    private func show(_ progress: MeaningIndexProgress) {
        self.progress = target == nil || isErased ? nil : progress
    }

    // MARK: Searching

    /// The chats with a message that means something close to what was typed, closest first, leaving out those
    /// given. Nothing while searching by meaning is off or the server does not answer. The chats are then read
    /// again, so that what changed since is found the next time. What was typed is not sent to an address that is
    /// not the one last acted on.
    public func related(
        to query: String,
        in conversations: [Conversation],
        projectID: Project.ID?,
        excluding excluded: Set<Conversation.ID>
    ) async -> [ChatSearchResult] {
        guard let target, isAddressSettled else {
            return []
        }
        let found = await interactor.related(to: query, in: conversations, projectID: projectID, excluding: excluded, target: target)
        refresh()
        return found
    }

    // MARK: Settings

    /// Asks the chat server which embedding models it has, for the settings to offer.
    public func loadModels() async {
        guard let baseURL = settingsStore.settings.ollamaURL else {
            models = nil
            return
        }
        models = try? await fetchModels(baseURL)
    }

    /// The setting or the model was changed: switched off, the index is deleted; otherwise the chats are read, anew
    /// where the model is another. A reading under way with another model or server is stopped, so that nothing
    /// more it makes is kept, and one with the new follows it.
    public func settingsChanged() async {
        addressActedOn = address
        guard let target else {
            await delete()
            return
        }
        isErased = false
        if reading != nil, readingTarget != target {
            reading?.cancel()
        }
        refresh()
    }

    /// Deletes the index, as Clear in the settings does, and as the settings do once another address for the chat
    /// server has been typed and its field left: the address as it stands is from then the one acted on. While
    /// searching by meaning is on, the index is made again.
    public func clear() async {
        addressActedOn = address
        await delete()
        refresh()
    }

    /// Deletes the index and stops reading, as erasing everything does: no reading is begun again, not even one
    /// that was owed, until the settings are next changed. A file that cannot be removed is thrown.
    public func erase() async throws {
        isErased = true
        try await remove()
    }

    /// Stops the reading under way, forgets any that was owed, and removes what was read and its file.
    private func remove() async throws {
        reading?.cancel()
        isAnotherOwed = false
        progress = nil
        documentProgress = [:]
        try await interactor.clear()
    }

    /// Deletes the index. A file that cannot be removed is logged, and removed with the next clearing.
    private func delete() async {
        do {
            try await remove()
        } catch {
            Logger(for: MeaningSearchStore.self).error("The index for search by meaning could not be removed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
