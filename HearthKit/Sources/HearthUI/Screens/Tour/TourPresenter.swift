import HearthDomain

/// What the tour tells the coordinator: that it is owed and may be shown, and that it should close.
@MainActor
protocol TourPresenterDelegate: AnyObject {
    /// The tour is owed to a new install, and nothing stands in its way: it is to be shown over the chat.
    func tourPresenterDidRequestPresentation(_ presenter: TourPresenter)
    func tourPresenterDidFinish(_ presenter: TourPresenter)
}

/// Runs the welcome tour: whether it is owed as the app opens, the stepping through its pages, and the note that it
/// was seen.
///
/// It is owed once, to a new install (`TourRules`). It is never shown while the app is locked or while something
/// else is over the chat; it waits, and is offered again when the app is unlocked or comes forward. Leaving it by
/// Skip, by Get started or by swiping the sheet away notes it as seen. The row in the settings opens the same tour
/// at any time.
@MainActor
final class TourPresenter {
    /// What the tour is built from.
    struct Dependencies {
        /// Whether the tour was seen, kept between launches.
        let store: TourStore
        /// What the launch arguments ask of the tour.
        let launch: TourLaunchKind
        let pages: [TourPageViewConfiguration]
        /// Whether any chats are saved on the device, asked once they have been read.
        let hasConversations: @MainActor () -> Bool
        /// Whether the app is unlocked with nothing over the chat, so that the tour may be shown.
        let isChatClear: @MainActor () -> Bool
    }

    let viewModel: TourViewModel
    weak var delegate: (any TourPresenterDelegate)?

    private let dependencies: Dependencies
    /// Whether the tour is owed at this launch and has not yet been shown.
    private var isOwed = false
    /// Whether what is saved has been weighed at this launch, which is done once.
    private var hasDecided = false

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
        viewModel = TourViewModel(pages: dependencies.pages)
    }

    // MARK: Opening

    /// The saved chats have been read: decides whether the tour is owed, and shows it if nothing stands in its way.
    /// Someone with chats already is updating the app, and has the tour noted as seen without being shown it.
    func storesLoadedAction() {
        guard !hasDecided else {
            return
        }
        hasDecided = true
        let decision = TourRules().decision(
            launch: dependencies.launch,
            hasSeenTour: dependencies.store.hasSeenTour,
            hasConversations: dependencies.hasConversations()
        )
        switch decision {
        case .show:
            isOwed = true
            presentIfOwedAction()
        case .markSeen:
            dependencies.store.markSeen()
        case .leave:
            break
        }
    }

    /// Shows a tour that is owed, unless the app is locked or something is over the chat. Called again when the app
    /// is unlocked and when it comes forward, so that a tour held back is shown once the way is clear.
    func presentIfOwedAction() {
        guard isOwed, dependencies.isChatClear() else {
            return
        }
        isOwed = false
        viewModel.pageIndex = 0
        delegate?.tourPresenterDidRequestPresentation(self)
    }

    /// Readies the tour to be read again from its first page, as the row in the settings asks.
    func begin() {
        isOwed = false
        viewModel.pageIndex = 0
    }

    // MARK: Stepping

    /// Goes on to the next page. On the last one it finishes the tour.
    func continueAction() {
        guard !viewModel.isLastPage else {
            finishAction()
            return
        }
        viewModel.pageIndex += 1
    }

    /// Goes back a page, if there is one before.
    func backAction() {
        guard !viewModel.isFirstPage else {
            return
        }
        viewModel.pageIndex -= 1
    }

    // MARK: Leaving

    /// Leaves the tour, by Skip before its end or by Get started at it: it is noted as seen, and the sheet is asked
    /// to close.
    func finishAction() {
        dependencies.store.markSeen()
        delegate?.tourPresenterDidFinish(self)
    }

    /// The sheet has gone, by a button or by a swipe: the tour counts as seen either way.
    func sheetDidDismissAction() {
        dependencies.store.markSeen()
    }
}
