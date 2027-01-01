import Foundation
import HearthData

/// How the domain reads and writes the personas.
public typealias PersonaDataProvider = ListDataProvider<Persona>

public extension PersonaDataProvider {
    /// Personas kept as one JSON file, on the device only.
    static func live(service: FileStoreService = FileStoreService(directoryName: "Personas")) -> PersonaDataProvider {
        .jsonFile(service: service, fileName: "personas.json")
    }
}
