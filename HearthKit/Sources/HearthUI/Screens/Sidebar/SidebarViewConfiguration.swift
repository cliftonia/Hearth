import Foundation
import HearthDomain

/// One chat in the list.
struct SidebarRowViewConfiguration: Hashable, Identifiable {
    let id: Conversation.ID
    let title: String
    let isPinned: Bool
    let isPrivate: Bool
    /// Whether the chat belongs to a project that still exists.
    let isInProject: Bool
    /// Whether the hub filed the chat as the answer to a scheduled task.
    let isFromTask: Bool
    /// The first of the chat's tags, which are read out with it; the list shows the tags only under their own heading.
    let tags: [String]
}

/// One chat a search found, as a row: the chat, and beneath it the line of the message that best answers the search.
struct SidebarSearchResultViewConfiguration: Hashable, Identifiable {
    let row: SidebarRowViewConfiguration
    /// The message found; `nil` for a chat found by its title alone, which shows no line beneath it.
    let match: SidebarSearchMatchViewConfiguration?

    var id: Conversation.ID { row.id }
}

/// What a search found in a chat, as the line beneath the chat's title shows it: a message, or one of its tags.
struct SidebarSearchMatchViewConfiguration: Hashable {
    /// The message, which the chat is opened at; `nil` for a chat found by a tag, which opens where it rests.
    let messageID: Message.ID?
    /// Who wrote the message: the user, or the app. For a tag, the word that says it is one.
    let speaker: String
    /// The part of the message around the words searched for, on one line; or the tag.
    let snippet: String
    /// Where the words searched for stand in `snippet`, counted in characters, for showing them stronger.
    let emphasis: [Range<Int>]
}

/// What a search is run again for: the words typed, the project or the tag being looked at, whether the list can
/// be seen, and the chats as they stand.
struct SidebarSearchKey: Hashable {
    let query: String
    let projectID: Project.ID?
    let tag: String?
    let isOnScreen: Bool
    /// When each chat last changed, in the list's order; empty while nothing is searched for or the list is out
    /// of sight.
    let stamps: [Date]
}

/// One project, as a row: in the list above the chats, as the heading while its chats alone are shown, and in
/// the sheet that files a chat.
struct ProjectRowViewConfiguration: Hashable, Identifiable {
    let id: Project.ID
    let name: String
}

/// The headings chats are sorted under, in the order they appear.
enum SidebarGroupKind: Hashable, CaseIterable {
    case pinned
    /// The chats a scheduled task filed, newest first, kept apart from the dated groups.
    case scheduledTasks
    case today
    case yesterday
    case previousWeek
    case earlier
}

/// A heading and the chats beneath it.
struct SidebarGroupViewConfiguration: Hashable, Identifiable {
    let id: SidebarGroupKind
    let title: String
    let rows: [SidebarRowViewConfiguration]
}

/// How the server stands: shown as the dot on the settings button, and read out by VoiceOver.
struct ServerStatusViewConfiguration: Hashable {
    let host: String
    let detail: String
    let isOnline: Bool
}

/// The user, as the row at the foot of a Mac's chat list shows them: a letter in a round badge, and their name.
struct AccountRowViewConfiguration: Hashable {
    /// The first letter of the name, in capitals; empty when no name has been given, and a symbol stands in for it.
    let initial: String
    /// What the user likes to be called, or failing that their name in full; `nil` when neither has been given.
    let name: String?

    init(profile: UserProfile) {
        name = [profile.nickname, profile.fullName].first { !$0.isEmpty }
        initial = name?.first.map { String($0).uppercased() } ?? ""
    }
}
