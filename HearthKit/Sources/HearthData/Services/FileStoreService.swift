import Foundation

/// Keeps named blobs as files in one directory under Application Support.
public struct FileStoreService: Sendable {
    private let directoryURL: URL

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
    }

    /// Keeps the files in a directory of the given name under Application Support.
    public init(directoryName: String) {
        self.init(directoryURL: URL.applicationSupportDirectory.appending(path: directoryName, directoryHint: .isDirectory))
    }

    /// Writes the blob under the given name, replacing any already there. The directory is made if it is missing.
    public func save(_ data: Data, name: String) async throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try data.write(to: directoryURL.appending(path: name), options: .atomic)
    }

    /// Writes the blob as `save` does, and keeps the directory out of the device's backups: for what can be made
    /// again from what the app holds, and is large.
    public func saveOutsideBackups(_ data: Data, name: String) async throws {
        try await save(data, name: name)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var directory = directoryURL
        try directory.setResourceValues(values)
    }

    /// Every blob in the directory, in no particular order; none when the directory does not exist yet. Hidden
    /// files, such as the one a Mac's Finder leaves in a folder it has shown, are not blobs and are passed over.
    public func loadAll() async throws -> [Data] {
        let manager = FileManager.default
        guard manager.fileExists(atPath: directoryURL.path(percentEncoded: false)) else {
            return []
        }
        return try manager.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .map { try Data(contentsOf: $0) }
    }

    /// The named blob, read at once on the calling thread; `nil` when it is not there or cannot be read.
    /// Only for a small file that must be read before anything else happens.
    public func loadNow(name: String) -> Data? {
        try? Data(contentsOf: directoryURL.appending(path: name))
    }

    /// Removes every blob, and the directory with them. Emptying a directory that is not there is not an error.
    public func deleteAll() async throws {
        guard FileManager.default.fileExists(atPath: directoryURL.path(percentEncoded: false)) else {
            return
        }
        try FileManager.default.removeItem(at: directoryURL)
    }

    /// Removes the named blob. Deleting one that is not there is not an error.
    public func delete(name: String) async throws {
        let fileURL = directoryURL.appending(path: name)
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else {
            return
        }
        try FileManager.default.removeItem(at: fileURL)
    }
}
