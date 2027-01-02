import Foundation
import HearthCore
import HearthDomain
import os

/// What the tags sheet tells the coordinator: that it should close, or come back.
@MainActor
protocol TagsPresenterDelegate: AnyObject {
    func tagsPresenterDidFinish(_ presenter: TagsPresenter)
    /// The sheet was put away by a swipe and a change could not be saved: it should be shown again, to say so.
    func tagsPresenterDidFailAfterDismissal(_ presenter: TagsPresenter)
}

/// Adds tags to one chat and takes them from it. Every change is saved as it is made; there is nothing to confirm.
@MainActor
final class TagsPresenter {
    let viewModel = TagsViewModel()
    weak var delegate: (any TagsPresenterDelegate)?

    private let conversationStore: ConversationStore
    private let logger = Logger(for: TagsPresenter.self)
    /// The change being saved, which also waits for those begun before it, and says whether all of them were saved;
    /// `nil` once none is under way.
    private var lastChange: Task<Bool, Never>?
    /// How often the sheet has been opened, and the opening Done was last asked to end while it still waits to: a
    /// second Done then changes nothing, and one that ends late never closes a sheet opened since.
    private var openings = 0
    private var closingOpening: Int?

    init(conversationStore: ConversationStore) {
        self.conversationStore = conversationStore
    }

    // MARK: What the sheet shows

    /// The tags the sheet listed when it opened, each with its chats counted as they now stand and ticked where
    /// the chat carries it. Which rows there are and their order do not change while the sheet is open, so no row
    /// moves or goes from under a finger: a tag no chat carries any longer stays, unticked, with no chats.
    var rows: [TagRowViewConfiguration] {
        let own = chatTags
        let inUse = Dictionary(conversationStore.tags.map { ($0.id, $0) }) { first, _ in first }
        return viewModel.listedTags.map { listed in
            let counted = inUse[TagRule.key(listed)]
            return TagRowViewConfiguration(name: counted?.name ?? listed, count: counted?.count ?? 0, isOn: TagRule.holds(listed, in: own))
        }
    }

    /// Whether the chat carries as many tags as a chat may, so that no more can be added.
    var isFull: Bool {
        chatTags.count >= TagRule.maximumCount
    }

    /// Whether the chat being tagged is no longer among the saved chats, as when another device deleted it while
    /// the sheet was open.
    var isChatGone: Bool {
        viewModel.conversationID.map { conversationStore.conversation(for: $0) == nil } ?? false
    }

    /// The tags of the chat being tagged; none once the chat has gone.
    private var chatTags: [String] {
        viewModel.conversationID.flatMap { conversationStore.conversation(for: $0) }?.tags ?? []
    }

    // MARK: Opening

    /// Readies the sheet for a chat before it opens, and settles the rows it lists until it closes: every tag in
    /// use, in the store's order, the chat's own first and then the rest.
    func begin(for conversationID: Conversation.ID) {
        openings += 1
        viewModel.conversationID = conversationID
        viewModel.draft = ""
        viewModel.isShowingSaveFailure = false
        let own = chatTags
        let inUse = conversationStore.tags.map(\.name)
        viewModel.listedTags = inUse.filter { TagRule.holds($0, in: own) } + inUse.filter { !TagRule.holds($0, in: own) }
    }

    // MARK: Typing

    /// Looks at what has been typed, in the same turn as the change to it: a comma or a line break ends a tag, so
    /// only what follows the last of them stays in the field.
    ///
    /// The field is rewritten here and now, never after a wait, so that no letter typed meanwhile is written over.
    ///
    /// - Returns: What was typed before the last comma or line break, for `addAction` to save; `nil` while
    ///   nothing typed ends a tag.
    func draftChangedAction() -> String? {
        guard let parts = TagRule.finished(in: viewModel.draft) else {
            return nil
        }
        viewModel.draft = parts.rest
        return parts.finished
    }

    /// Empties the field, as Return does, in the same turn.
    ///
    /// - Returns: What was in it, for `addAction` to save; `nil` if nothing but white space was.
    func submitAction() -> String? {
        let typed = viewModel.draft
        viewModel.draft = ""
        return typed.allSatisfy(\.isWhitespace) ? nil : typed
    }

    // MARK: Changing the chat's tags

    /// Adds the tags typed to the chat and saves it. A tag the sheet did not list is listed first, at the top of
    /// the chat's own. If the chat has gone the sheet closes.
    ///
    /// If they cannot be saved they are put back in the field, unless something else has been typed there meanwhile.
    ///
    /// - Returns: Whether the tags, and every change still being saved, were saved, or there was nothing to save.
    @discardableResult
    func addAction(_ typed: String) async -> Bool {
        guard let conversationID = viewModel.conversationID, !closeIfChatGone() else {
            return true
        }
        let opening = openings
        let isSaved = await save { try await $0.addTags(typed, to: conversationID) }
        // The sheet may have been opened for another chat while this one was written.
        guard opening == openings else {
            return isSaved
        }
        let listed = Set(viewModel.listedTags.map(TagRule.key))
        let typedKeys = Set(TagRule.tags(in: typed).map(TagRule.key))
        viewModel.listedTags.insert(contentsOf: chatTags.filter { typedKeys.contains(TagRule.key($0)) && !listed.contains(TagRule.key($0)) }, at: 0)
        if !isSaved, viewModel.draft.isEmpty, TagRule.adding(typed, to: chatTags, inUse: []) != chatTags {
            viewModel.draft = typed
        }
        return isSaved
    }

    /// Gives the chat a tag it does not carry, or takes away one it does. If the chat has gone the sheet closes.
    func toggleAction(_ row: TagRowViewConfiguration) async {
        guard let conversationID = viewModel.conversationID, !closeIfChatGone() else {
            return
        }
        _ = await save { store in
            if row.isOn {
                try await store.removeTag(row.name, from: conversationID)
            } else {
                try await store.addTags(row.name, to: conversationID)
            }
        }
    }

    /// Makes a change and waits for it, and for those still being saved, saying so if it could not be saved.
    ///
    /// - Returns: Whether all of them were saved.
    private func save(_ change: @escaping @MainActor (ConversationStore) async throws -> Void) async -> Bool {
        let earlier = lastChange
        let task = Task {
            var isSaved = true
            do {
                try await change(conversationStore)
            } catch {
                logger.error("Changing a chat's tags failed: \(error.localizedDescription, privacy: .public)")
                viewModel.isShowingSaveFailure = true
                isSaved = false
            }
            let isEarlierSaved = await earlier?.value ?? true
            return isSaved && isEarlierSaved
        }
        lastChange = task
        let isSaved = await task.value
        if lastChange == task {
            lastChange = nil
        }
        return isSaved
    }

    // MARK: Closing

    /// Closes the sheet, as Done and Escape ask, once a tag typed but not yet entered has been added and every change
    /// still being saved has been. If one cannot be saved the sheet stays open, says so, and keeps what was typed.
    func closeAction() async {
        let opening = openings
        guard closingOpening != opening else {
            return
        }
        closingOpening = opening
        let isSaved = await finishSaving()
        guard opening == openings else {
            return
        }
        closingOpening = nil
        if isSaved {
            delegate?.tagsPresenterDidFinish(self)
        }
    }

    /// The sheet has been put away by a swipe: a tag typed but not yet entered is added all the same. If that, or a
    /// change still being saved, cannot be saved the sheet is asked back, unless it has been opened again since.
    func dismissedAction() async {
        let opening = openings
        let isSaved = await finishSaving()
        if !isSaved, opening == openings {
            delegate?.tagsPresenterDidFailAfterDismissal(self)
        }
    }

    /// Adds a tag typed but not yet entered, and waits for every change still being saved.
    ///
    /// - Returns: Whether all of them were saved.
    private func finishSaving() async -> Bool {
        if let pending = submitAction() {
            return await addAction(pending)
        }
        return await lastChange?.value ?? true
    }

    /// The chats have changed, as the view tells: a sheet whose chat has gone closes.
    func chatChangedAction() {
        closeIfChatGone()
    }

    /// Closes the sheet if the chat it tags has gone.
    ///
    /// - Returns: Whether it had.
    @discardableResult
    private func closeIfChatGone() -> Bool {
        guard isChatGone else {
            return false
        }
        viewModel.draft = ""
        delegate?.tagsPresenterDidFinish(self)
        return true
    }
}
