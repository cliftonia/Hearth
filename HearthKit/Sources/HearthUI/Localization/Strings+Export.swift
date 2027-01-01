import Foundation

// Sharing a chat as a file: the kinds offered under Share, and what the page that is shared says of itself.
extension Strings {
    static let exportText = String(localized: "export.text", defaultValue: "Text", bundle: .module)
    static let exportPDF = String(localized: "export.pdf", defaultValue: "PDF", bundle: .module)
    static let exportWebPage = String(localized: "export.webPage", defaultValue: "Web page", bundle: .module)
    static let exportFileName = String(localized: "export.fileName", defaultValue: "Chat", bundle: .module)
    static let exportPictureLeftOut = String(localized: "export.pictureLeftOut", defaultValue: "Picture left out to keep the file small.", bundle: .module)
    static let errorExportFailed = String(localized: "error.exportFailed", defaultValue: "The file could not be made. The chat is as it was.", bundle: .module)

    /// - Parameter date: The moment of export, already written out as the user's region writes one.
    static func exportFooter(date: String) -> String {
        String(localized: "export.footer", defaultValue: "Exported from Hearth on \(date)", bundle: .module)
    }
}
