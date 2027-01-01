import Foundation
import HearthData

/// How the domain reads and writes the saved prompts.
public typealias PromptDataProvider = ListDataProvider<SavedPrompt>

public extension PromptDataProvider {
    /// Prompts kept as one JSON file, on the device only.
    static func live(service: FileStoreService = FileStoreService(directoryName: "Prompts")) -> PromptDataProvider {
        .jsonFile(service: service, fileName: "prompts.json")
    }
}
