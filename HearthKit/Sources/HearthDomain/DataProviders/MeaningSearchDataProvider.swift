import Foundation
import HearthData

/// How the domain reaches what searching by meaning needs: the chat server's embedding models, and the files the
/// indexes are kept in on this device, one for the chats and one for the passages of projects' reference files.
public struct MeaningSearchDataProvider: Sendable {
    /// The vectors the named model on the given server makes of the texts, one for each and in their order.
    public let embed: @Sendable (_ baseURL: URL, _ model: String, _ texts: [String]) async throws -> [[Float]]
    /// The names of the models on the given server that the index may be made with.
    public let fetchModels: @Sendable (URL) async throws -> [String]
    /// The bytes of the index's file; `nil` when there is none.
    public let load: @Sendable () -> Data?
    /// Writes the index's file in place of any already there.
    public let save: @Sendable (Data) async throws -> Void
    /// The bytes of the file of the passages' index; `nil` when there is none.
    public let loadPassages: @Sendable () -> Data?
    /// Writes the file of the passages' index in place of any already there.
    public let savePassages: @Sendable (Data) async throws -> Void
    /// Removes both indexes' files. Removing what is not there is not an error.
    public let delete: @Sendable () async throws -> Void

    public init(
        embed: @escaping @Sendable (_ baseURL: URL, _ model: String, _ texts: [String]) async throws -> [[Float]],
        fetchModels: @escaping @Sendable (URL) async throws -> [String] = { _ in [] },
        load: @escaping @Sendable () -> Data? = { nil },
        save: @escaping @Sendable (Data) async throws -> Void = { _ in },
        loadPassages: @escaping @Sendable () -> Data? = { nil },
        savePassages: @escaping @Sendable (Data) async throws -> Void = { _ in },
        delete: @escaping @Sendable () async throws -> Void = {}
    ) {
        self.embed = embed
        self.fetchModels = fetchModels
        self.load = load
        self.save = save
        self.loadPassages = loadPassages
        self.savePassages = savePassages
        self.delete = delete
    }
}

public extension MeaningSearchDataProvider {
    /// The name of the index's file in its directory.
    private static let fileName = "index.bin"
    /// The name of the file of the passages' index, beside it.
    private static let passagesFileName = "passages.bin"

    /// The user's chat server, and two files in a directory of their own under Application Support, which is left
    /// out of the device's backups: the indexes can be made again, and are never synced or exported.
    static func live(
        service: OllamaService = OllamaService(),
        files: FileStoreService = FileStoreService(directoryName: "MeaningIndex")
    ) -> MeaningSearchDataProvider {
        MeaningSearchDataProvider(
            embed: { try await service.embed(baseURL: $0, model: $1, input: $2) },
            fetchModels: { baseURL in
                try await service.fetchModels(baseURL: baseURL)
                    .filter { EmbeddingModelRule.offers(name: $0.name, capabilities: $0.capabilities, isPassedOn: $0.remoteHost != nil) }
                    .map(\.name)
                    .sorted()
            },
            load: { files.loadNow(name: fileName) },
            save: { try await files.saveOutsideBackups($0, name: fileName) },
            loadPassages: { files.loadNow(name: passagesFileName) },
            savePassages: { try await files.saveOutsideBackups($0, name: passagesFileName) },
            delete: { try await files.deleteAll() }
        )
    }
}
