import Foundation
import HearthDomain

// The tags above the chat list, and narrowing the list to one tag's chats.
extension SidebarPresenter {
    /// The tags to list: every tag in use, or while searching those whose name holds what was typed, whatever the
    /// case (`TagRule.key` of the one holds that of the other). None while a project's chats are being looked at,
    /// when the list is narrowed by the project.
    var tags: [TagCount] {
        guard selectedProject == nil else {
            return []
        }
        let needle = TagRule.key(viewModel.query.trimmingCharacters(in: .whitespaces))
        return conversationStore.tags.filter { needle.isEmpty || $0.id.contains(needle) }
    }

    /// The tag whose chats alone are listed, as it is shown. `nil` when every chat is listed, and once no chat
    /// carries the tag that was being looked at, so that the list is never left empty by a tag that has gone.
    var selectedTag: String? {
        guard let tag = viewModel.selectedTag else {
            return nil
        }
        return conversationStore.tags.first { $0.id == TagRule.key(tag) }?.name
    }

    /// The chats the list is made from: every chat, or those that carry the tag being looked at.
    var listedConversations: [Conversation] {
        guard let tag = selectedTag else {
            return conversationStore.conversations
        }
        return conversationStore.conversations.filter { TagRule.holds(tag, in: $0.tags) }
    }

    /// Narrows the list to the chats with one tag, or, for the tag already being looked at, lists every chat again.
    func selectTagAction(_ tag: String) {
        viewModel.selectedTag = selectedTag.map(TagRule.key) == TagRule.key(tag) ? nil : tag
    }

    /// Goes back from a tag's chats to every chat.
    func clearTagAction() {
        viewModel.selectedTag = nil
    }

    /// The tag being looked at has changed, as the view tells: one that no chat carries any longer is forgotten, so
    /// that it does not narrow the list again should a chat be given it later.
    func tagsChangedAction() {
        if selectedTag == nil {
            viewModel.selectedTag = nil
        }
    }
}
