import Foundation

// Bookmarking a message of a chat, and the list of a chat's bookmarked messages.
extension Strings {
    static let bookmark = String(localized: "bookmarks.add", defaultValue: "Bookmark", bundle: .module)
    static let removeBookmark = String(localized: "bookmarks.remove", defaultValue: "Remove bookmark", bundle: .module)
    static let bookmarked = String(localized: "bookmarks.mark", defaultValue: "Bookmarked", bundle: .module)
    static let bookmarks = String(localized: "bookmarks.title", defaultValue: "Bookmarks", bundle: .module)
    static let bookmarkShowHint = String(localized: "bookmarks.showHint", defaultValue: "Shows the message in the chat", bundle: .module)
}
