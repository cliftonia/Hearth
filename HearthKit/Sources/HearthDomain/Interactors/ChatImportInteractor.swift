import Foundation
import HearthCore
import os

/// Why chats could not be brought in from a file.
public enum ChatImportError: Error, Sendable, Equatable {
    /// The file could not be opened or read.
    case unreadableFile
    /// The file is larger than an export is taken to be.
    case fileTooLarge
    /// The file is not the list of chats an export holds.
    case notAnExport
    /// A chat could not be written to the device. Those before it were kept.
    case saveFailed
}

/// Brings the chats of a ChatGPT data export into Hearth: reads the chosen file and works out the chats away from
/// the main actor, then adds the new ones through the store, as ordinary chats. What `ChatGPTImport` reads from the
/// file is kept as text and nothing more; the logs hold counts, never a title or a message.
public final class ChatImportInteractor: Sendable {
    /// How an import went.
    public struct Outcome: Sendable, Equatable {
        public let importedCount: Int
        /// How many chats of the file were already on the device, and were left as they are.
        public let alreadyHereCount: Int
        /// How many entries of the file could not be read as a chat.
        public let unreadableCount: Int
        /// Whether the file held more new chats than are taken at once, so that choosing it again brings more.
        public let isCapped: Bool

        public init(importedCount: Int, alreadyHereCount: Int = 0, unreadableCount: Int = 0, isCapped: Bool = false) {
            self.importedCount = importedCount
            self.alreadyHereCount = alreadyHereCount
            self.unreadableCount = unreadableCount
            self.isCapped = isCapped
        }
    }

    /// The largest file read on any device, in bytes. The whole file is held in memory while it is read.
    public static let maximumFileBytes = 400 * 1024 * 1024

    /// The largest file read on a device with the given memory, in bytes: an eighth of its memory, and never more
    /// than `maximumFileBytes`, so that a phone is not asked to hold what only a Mac has room for.
    public static func maximumFileBytes(physicalMemory: UInt64) -> Int {
        min(maximumFileBytes, Int(clamping: physicalMemory / 8))
    }

    private let store: ConversationStore
    private let transformer: ChatGPTImport
    /// The bytes of the file at an address.
    private let read: @Sendable (URL) throws -> Data
    /// The time given to a chat of the file that tells none of its own.
    private let now: @Sendable () -> Date
    private let logger = Logger(for: ChatImportInteractor.self)

    /// - Parameter pictureLabel: What stands for a message of the user's that held only pictures.
    public init(
        store: ConversationStore,
        pictureLabel: String,
        now: @escaping @Sendable () -> Date = { Date() },
        read: @escaping @Sendable (URL) throws -> Data = { try ChatImportInteractor.readFile(at: $0) }
    ) {
        self.store = store
        self.transformer = ChatGPTImport(pictureLabel: pictureLabel)
        self.now = now
        self.read = read
    }

    /// Adds the chats of the `conversations.json` at the given address that are not already held.
    ///
    /// Given up while it works, as before everything is erased, it writes nothing more: the reading is told to stop,
    /// and the chats are not handed to the store, or no more of them are.
    ///
    /// - Throws: `ChatImportError`, or `CancellationError` when the import was given up.
    @MainActor
    public func importChatGPT(from url: URL) async throws -> Outcome {
        let held = Set(store.conversations.map(\.id))
        let read = read
        let transformer = transformer
        let now = now()
        let reading = Task.detached(priority: .userInitiated) {
            let data: Data
            do {
                data = try read(url)
            } catch let error as ChatImportError {
                throw error
            } catch {
                throw ChatImportError.unreadableFile
            }
            return try transformer.result(from: data, held: held, now: now)
        }
        let result = try await withTaskCancellationHandler {
            try await reading.value
        } onCancel: {
            reading.cancel()
        }
        try Task.checkCancellation()
        do {
            let added = try await store.add(imported: result.conversations)
            logger.info("Imported \(added, privacy: .public) chats; \(result.unreadableCount, privacy: .public) unreadable")
            return Outcome(
                importedCount: added,
                // One that came to be held while the file was read is counted with those that were already.
                alreadyHereCount: result.alreadyHereCount + result.conversations.count - added,
                unreadableCount: result.unreadableCount,
                isCapped: result.isCapped
            )
        } catch is CancellationError {
            logger.info("Importing chats was given up")
            throw CancellationError()
        } catch {
            logger.error("Saving imported chats failed: \(error.localizedDescription, privacy: .public)")
            throw ChatImportError.saveFailed
        }
    }

    /// Reads a file the user chose. One from outside the app's own folder is only readable inside the access window
    /// opened here. The file is mapped rather than copied into memory where the system allows.
    ///
    /// - Parameter physicalMemory: The memory the device has, which sets how large a file is read.
    /// - Throws: `ChatImportError.fileTooLarge` for a file larger than the device is taken to have room for.
    public static func readFile(at url: URL, physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory) throws -> Data {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maximumFileBytes(physicalMemory: physicalMemory) {
            throw ChatImportError.fileTooLarge
        }
        return try Data(contentsOf: url, options: .mappedIfSafe)
    }
}
