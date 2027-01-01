import HearthDomain
import Observation

/// The tags sheet's own state: the chat being tagged and the tag being typed.
@MainActor
@Observable
final class TagsViewModel {
    /// The chat whose tags are shown. `nil` until the sheet has been opened for one.
    var conversationID: Conversation.ID?
    /// The tags the sheet lists, in the order of its rows and as they were spelled when listed. Settled when the
    /// sheet opens; a tag typed that was not among them is put first.
    var listedTags: [String] = []
    /// What has been typed into the field, not yet added.
    var draft = ""
    /// Whether to say that a tag could not be saved.
    var isShowingSaveFailure = false
}

/// One tag in the sheet: its name, how many chats carry it, and whether this chat does.
struct TagRowViewConfiguration: Hashable, Identifiable {
    let name: String
    /// How many chats carry the tag, this one included.
    let count: Int
    /// Whether the chat being tagged carries it.
    let isOn: Bool

    var id: String { TagRule.key(name) }
}
