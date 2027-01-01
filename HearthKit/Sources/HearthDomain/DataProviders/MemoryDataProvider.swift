import Foundation
import HearthData

/// How the domain reads and writes what is remembered about the user.
public typealias MemoryDataProvider = ListDataProvider<Memory>

public extension MemoryDataProvider {
    /// Memories kept as one JSON file, on the device only.
    static func live(service: FileStoreService = FileStoreService(directoryName: "Memory")) -> MemoryDataProvider {
        let file = jsonFile(service: service, fileName: "memories.json")
        return MemoryDataProvider(
            load: {
                let memories = try await file.load()
                // Memories saved before sync were each just given a new `syncID`; it is written back at once, so
                // that the next launch reads the same one.
                if let data = try await service.loadAll().first,
                   try JSONDecoder().decode([SyncIDProbe].self, from: data).contains(where: { $0.syncID == nil }) {
                    try await file.save(memories)
                }
                return memories
            },
            save: file.save
        )
    }

    /// Whether a saved memory already has its identifier for sync.
    private struct SyncIDProbe: Decodable {
        let syncID: UUID?
    }
}
