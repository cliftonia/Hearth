import Foundation
import HearthDomain

/// What the chat list searches with: the search itself, which is run away from the main actor, and the pause it
/// waits for before searching. A test gives its own, to stand in for the wait.
struct SidebarSearch: Sendable {
    /// The chats that answer the words typed, best first, among those of the chats given that the scope wants:
    /// all of them, one project's or one tag's. Every saved chat is given each time.
    var results: @Sendable (_ query: String, _ conversations: [Conversation], _ scope: ChatSearchScope) async -> [ChatSearchResult]
    /// Gives up what the search kept in memory of the chats.
    var forget: @Sendable () async -> Void
    /// Waits for the given time, and throws if the wait is cancelled.
    var sleep: @Sendable (Duration) async throws -> Void
    /// The chats with a message that means something close to the words typed, closest first, leaving out the
    /// chats given: those the words already found. Nothing unless searching by meaning is on and ready; the
    /// coordinator sets it.
    var related: @Sendable (_ query: String, _ conversations: [Conversation], _ projectID: Project.ID?, _ excluded: Set<Conversation.ID>) async
        -> [ChatSearchResult] = { _, _, _, _ in [] }

    /// The search over the saved chats, kept in memory by one `ChatSearchInteractor`.
    static func live() -> SidebarSearch {
        let interactor = ChatSearchInteractor()
        return SidebarSearch(
            results: { await interactor.results(for: $0, in: $1, scope: $2) },
            forget: { await interactor.forget() },
            sleep: { try await Task.sleep(for: $0) }
        )
    }
}

// Searching the chats: the words typed are searched for once the typing pauses, and what is found is listed best
// first in place of the dated groups.
extension SidebarPresenter {
    /// How long the typing must pause before the chats are searched.
    static let searchDelay: Duration = .milliseconds(200)

    /// What the search is run again for. The view calls `searchAction` whenever it changes. While the list is out
    /// of sight the chats are left out of it, so that a chat saved then starts no search.
    var searchKey: SidebarSearchKey {
        let query = searchedQuery
        let isOnScreen = isOnScreen()
        return SidebarSearchKey(
            query: query,
            projectID: selectedProject?.id,
            tag: selectedTag,
            isOnScreen: isOnScreen,
            stamps: query.isEmpty || !isOnScreen ? [] : conversationStore.conversations.map(\.modifiedAt)
        )
    }

    /// The words typed, without the spaces around them.
    private var searchedQuery: String {
        viewModel.query.trimmingCharacters(in: .whitespaces)
    }

    /// Searches the chats again for whatever else than the words typed the search depends on (`searchKey`), as the
    /// view asks: a chat changed, another project is looked at, or the list came into sight. While the list is
    /// out of sight no search is begun for these, and one under way is left to finish.
    func searchAction() {
        guard isOnScreen() || searchedQuery.isEmpty else {
            return
        }
        searchTyped()
    }

    /// Searches the chats for the words typed, once the typing has paused, in place of whatever search was under
    /// way. With nothing typed the list goes back to what it always shows, at once.
    ///
    /// It is called for every change to the words typed (`SidebarViewModel.onQueryChange`), wherever the list is
    /// thought to be: words are typed only into a field that can be seen. What a search found is shown only if it
    /// is still what is being searched for when it arrives; if it is not, the search is made again for what is,
    /// so the words in the field never rest on what an earlier search found.
    func searchTyped() {
        searchTask?.cancel()
        viewModel.isRelatedPending = false
        let query = searchedQuery
        let search = search
        guard !query.isEmpty else {
            viewModel.searchResults = nil
            viewModel.relatedResults = []
            searchTask = Task { await search.forget() }
            return
        }
        // While a tag's chats are being looked at, only they are searched: the search is given every chat and
        // told the tag, as it is told the project, so that it need not read the chats again when either changes.
        let everyChat = conversationStore.conversations
        let conversations = listedConversations
        let projectID = selectedProject?.id
        let tag = selectedTag
        searchTask = Task { [weak self] in
            do {
                try await search.sleep(Self.searchDelay)
            } catch {
                return
            }
            let found = await search.results(query, everyChat, ChatSearchScope(projectID: projectID, tag: tag))
            // A search that was overtaken while it ran says nothing: the one that overtook it will.
            guard !Task.isCancelled, let self else {
                return
            }
            guard query == searchedQuery, projectID == selectedProject?.id, tag == selectedTag else {
                searchTyped()
                return
            }
            viewModel.searchResults = rows(for: found)
            // What was related to the words before is not related to these.
            viewModel.relatedResults = []
            // The chats found by their words are shown first; those found by their meaning follow when they come.
            // Until they do, it is not said that no chat was found.
            viewModel.isRelatedPending = true
            let related = await search.related(query, conversations, projectID, Set(found.map(\.conversationID)))
            // A search that was overtaken leaves the waiting to the one that overtook it.
            guard !Task.isCancelled else {
                return
            }
            viewModel.isRelatedPending = false
            guard query == searchedQuery, projectID == selectedProject?.id, tag == selectedTag else {
                return
            }
            viewModel.relatedResults = rows(for: related)
        }
    }

    /// What was found as rows of the list. A chat that has gone since it was found is left out.
    private func rows(for results: [ChatSearchResult]) -> [SidebarSearchResultViewConfiguration] {
        let conversations = Dictionary(conversationStore.conversations.map { ($0.id, $0) }) { first, _ in first }
        let known = Set(projectStore.projects.map(\.id))
        return results.compactMap { result in
            guard let conversation = conversations[result.conversationID] else {
                return nil
            }
            let message = result.match.map { match in
                SidebarSearchMatchViewConfiguration(
                    messageID: match.messageID,
                    speaker: speaker(for: match.role),
                    snippet: match.snippet.text,
                    emphasis: match.snippet.emphasis
                )
            }
            // A chat found by one of its tags alone says so, where the line of a message would be. One found in a
            // message too shows the message, which a tap can jump to.
            let tag = result.tag.map { SidebarSearchMatchViewConfiguration(messageID: nil, speaker: Strings.tagMark, snippet: $0, emphasis: []) }
            return SidebarSearchResultViewConfiguration(row: ConversationGrouper().row(for: conversation, known: known), match: message ?? tag)
        }
    }

    /// Who wrote a message, as the line beneath a chat that was found says it.
    private func speaker(for role: MessageRole) -> String {
        switch role {
        case .user:
            Strings.searchSpeakerYou
        case .assistant:
            Strings.brand
        }
    }
}
