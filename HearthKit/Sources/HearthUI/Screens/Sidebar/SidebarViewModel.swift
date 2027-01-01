import HearthDomain
import Observation

/// The chat list's own state: what is being searched for, the project or the tag being looked at, and the chat
/// being renamed.
@MainActor
@Observable
final class SidebarViewModel {
    /// The words typed into the search field.
    var query = "" {
        didSet {
            if query != oldValue {
                onQueryChange?()
            }
        }
    }
    /// Told of every change to the words typed, however it was made, so that no letter goes unsearched for. Set by
    /// the presenter.
    @ObservationIgnored var onQueryChange: (@MainActor () -> Void)?
    /// The chats the search found, best first; `nil` while nothing is searched for, and until the first search has
    /// answered, when the list is shown as it always is.
    var searchResults: [SidebarSearchResultViewConfiguration]?
    /// The chats found by what they mean, closest first, listed beneath those found by their words. Empty until
    /// they arrive, and whenever searching by meaning is off or its server does not answer.
    var relatedResults: [SidebarSearchResultViewConfiguration] = []
    /// Whether the chats found by what they mean are still awaited, when it is too soon to say none were found.
    var isRelatedPending = false
    /// Whether to say that the search found no chat: the words found none, none is related, and none is awaited.
    var isSearchEmpty: Bool {
        searchResults?.isEmpty == true && relatedResults.isEmpty && !isRelatedPending
    }
    /// Whether the search field has been opened with its button. Kept here, not in the view, so that it outlasts the
    /// view being built afresh as the keyboard rises. The field also shows while it holds words.
    var isSearchOpen = false
    /// Whether anything is being searched for. Spaces alone are not a search.
    var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty
    }
    /// Whether the search field shows: it has been opened, or it holds words.
    var isSearchShowing: Bool {
        isSearchOpen || !query.isEmpty
    }

    /// Opens the search field, or closes it and forgets what was searched for.
    func toggleSearch() {
        let wasShowing = isSearchShowing
        if wasShowing {
            query = ""
        }
        isSearchOpen = !wasShowing
    }

    /// Whether what a search found is listed in place of the dated groups. Not so while the first search is still
    /// awaited, when the list stays as it was.
    var hasSearchResults: Bool {
        searchResults != nil
    }

    /// Whether a section's rows are hidden, given the sections folded. Nothing is hidden while what a search found
    /// is listed, so a match is never folded out of sight; until then the list stays as it was.
    func isFolded(_ kind: SidebarFoldKind, in folds: SidebarFolds) -> Bool {
        !hasSearchResults && folds.isFolded(kind)
    }
    /// The project whose chats alone are listed; `nil` lists every chat.
    var selectedProjectID: Project.ID?
    /// The tag whose chats alone are listed; `nil` lists every chat. Never set while a project's chats are listed.
    var selectedTag: String?
    /// Whether the rename alert is showing.
    var isRenaming = false
    var renameDraft = ""
    var renamingID: Conversation.ID?
    /// Whether to say that a change to a chat could not be saved.
    var isShowingSaveFailure = false
    /// The chat whose deletion is being asked about; the question shows while it is set.
    var deletingID: Conversation.ID?
    /// Whether the question that confirms deleting a chat is showing. Bound to the dialog, which clears it on any answer.
    var isConfirmingDelete: Bool {
        get { deletingID != nil }
        set {
            if !newValue {
                deletingID = nil
            }
        }
    }
    /// Counts the requests to put the cursor in the search field, as the keyboard's Find makes.
    var searchFocusRequestCount = 0
}
