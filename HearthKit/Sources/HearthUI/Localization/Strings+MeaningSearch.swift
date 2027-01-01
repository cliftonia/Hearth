import Foundation

// Searching the chats by what they mean: its page in the settings, and what its row says of it.
// swiftlint:disable line_length
extension Strings {
    static let meaningSearch = String(localized: "meaningSearch.title", defaultValue: "Search by meaning", bundle: .module)
    static let meaningSearchFooter = String(localized: "meaningSearch.footer", defaultValue: "Searching the chat list also finds chats about what you typed, even when they share no words with it. They are listed under Related. Your chat server reads each message once to make an index, which is kept on this device only. Private chats are never read.", bundle: .module)
    static let meaningSearchModel = String(localized: "meaningSearch.model", defaultValue: "Embedding model", bundle: .module)
    static let meaningSearchNoModels = String(localized: "meaningSearch.noModels", defaultValue: "Add an embedding model to your chat server to search by meaning.", bundle: .module)
    static let meaningSearchNoServer = String(localized: "meaningSearch.noServer", defaultValue: "The chat server did not answer, so its embedding models could not be listed.", bundle: .module)
    static let meaningSearchNeedsModel = String(localized: "meaningSearch.needsModel", defaultValue: "Needs an embedding model", bundle: .module)
    static let meaningIndexHeader = String(localized: "meaningSearch.index.header", defaultValue: "Index", bundle: .module)
    static let meaningIndexFooter = String(localized: "meaningSearch.index.footer", defaultValue: "Clear deletes the index from this device. While search by meaning is on, it is made again in the background.", bundle: .module)
    static let meaningIndexNotStarted = String(localized: "meaningSearch.index.notStarted", defaultValue: "No messages read yet", bundle: .module)
    static let meaningIndexClear = String(localized: "meaningSearch.index.clear", defaultValue: "Clear", bundle: .module)

    static func meaningIndexProgress(number: Int, total: Int) -> String {
        String(localized: "meaningSearch.index.progress", defaultValue: "\(number) of \(total) messages read", bundle: .module)
    }

    static func meaningSearchOn(progress: String) -> String {
        String(localized: "meaningSearch.on", defaultValue: "On · \(progress)", bundle: .module)
    }
}
// swiftlint:enable line_length
