import Foundation
import HearthData

/// How the domain reads and writes a list that is kept whole: the saved prompts, the personas, the memories.
public struct ListDataProvider<Element: Codable & Sendable>: Sendable {
    public let load: @Sendable () async throws -> [Element]
    public let save: @Sendable ([Element]) async throws -> Void

    public init(load: @escaping @Sendable () async throws -> [Element], save: @escaping @Sendable ([Element]) async throws -> Void) {
        self.load = load
        self.save = save
    }

    /// A list kept as one JSON file in a folder of its own, on the device only. A folder with no file is an empty list.
    public static func jsonFile(service: FileStoreService, fileName: String) -> ListDataProvider {
        ListDataProvider(
            load: {
                guard let data = try await service.loadAll().first else {
                    return []
                }
                return try JSONDecoder().decode([Element].self, from: data)
            },
            save: { elements in
                try await service.save(try JSONEncoder().encode(elements), name: fileName)
            }
        )
    }
}
