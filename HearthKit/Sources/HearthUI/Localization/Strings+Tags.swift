import Foundation

// Tagging a chat: the sheet that adds and removes a chat's tags, the tags in the chat list, and a chat found by one.
extension Strings {
    static let tags = String(localized: "tags.title", defaultValue: "Tags", bundle: .module)
    static let tagsEllipsis = String(localized: "tags.open", defaultValue: "Tags…", bundle: .module)
    static let tagAdd = String(localized: "tags.add", defaultValue: "Add a tag", bundle: .module)
    static let tagLimitNote = String(localized: "tags.limit", defaultValue: "A chat can have up to 8 tags.", bundle: .module)
    static let tagMark = String(localized: "tags.mark", defaultValue: "Tag", bundle: .module)
    static let tagClearFilter = String(localized: "tags.clearFilter", defaultValue: "Clear tag filter", bundle: .module)
    static func tagFilter(name: String) -> String {
        String(localized: "tags.filter", defaultValue: "Tag: \(name)", bundle: .module)
    }
    static func tagsSpoken(names: String) -> String {
        String(localized: "tags.spoken", defaultValue: "Tags: \(names)", bundle: .module)
    }
    static func tagChatCount(_ total: Int) -> String {
        String(localized: "tags.chatCount", defaultValue: "\(total) chats", bundle: .module) // one: "\(total) chat"
    }
}
