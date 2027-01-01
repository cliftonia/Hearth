import Foundation

/// The kinds of file a chat is shared as, besides its text.
enum ChatFileKind: Sendable {
    case pdf
    case webPage

    /// What the file's name ends in.
    var fileExtension: String {
        switch self {
        case .pdf:
            "pdf"
        case .webPage:
            "html"
        }
    }
}

/// What making a chat's file asks of the device: printing a page as a PDF, and keeping the file until it is shared.
struct ChatFileExporter {
    /// A web page, given as its HTML, printed as a PDF on the paper of the user's region.
    var renderPDF: @MainActor (String) async throws -> Data
    /// Writes a file of the given name to the folder shared files wait in, and says where it is.
    var write: @Sendable (Data, String) async throws -> URL
    /// Removes a file once the share sheet has finished with it.
    var remove: @Sendable (URL) async -> Void

    /// Where shared files wait: a folder of their own among the temporary files, which the system may also clear.
    private static var folder: URL {
        FileManager.default.temporaryDirectory.appending(path: "ChatExports", directoryHint: .isDirectory)
    }

    /// The device's own: a web view that prints, and the temporary folder.
    ///
    /// The folder is emptied before each file is written, so a file left behind by a share that never ended, as when
    /// the app was closed under the share sheet, goes with the next one.
    static func live() -> ChatFileExporter {
        ChatFileExporter(
            renderPDF: { try await WebPagePDF.data(fromHTML: $0, paper: PaperKind(regionCode: Locale.current.region?.identifier)) },
            write: { data, name in
                try? FileManager.default.removeItem(at: folder)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = folder.appending(path: name, directoryHint: .notDirectory)
                try data.write(to: file, options: .atomic)
                return file
            },
            remove: { try? FileManager.default.removeItem(at: $0) }
        )
    }
}
