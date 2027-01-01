import Foundation

// What searching the chats finds: the line beneath a chat that was found, and the list with nothing in it.
extension Strings {
    static let searchSpeakerYou = String(localized: "search.speaker.you", defaultValue: "You", bundle: .module)
    static let searchResults = String(localized: "search.results", defaultValue: "Results", bundle: .module)
    static let searchRelated = String(localized: "search.related", defaultValue: "Related", bundle: .module)
    static let searchNoResults = String(localized: "search.noResults", defaultValue: "No chats found", bundle: .module)
    static func searchResultLabel(title: String, speaker: String, snippet: String) -> String {
        String(localized: "search.resultLabel", defaultValue: "\(title). \(speaker): \(snippet)", bundle: .module)
    }
}
