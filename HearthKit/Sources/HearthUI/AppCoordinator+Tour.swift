import Foundation
import HearthDomain

// The welcome tour: shown once over the chat on a new install, and again over the settings from its row there.
extension AppCoordinator {
    /// The tour is offered only while the app is unlocked and nothing is over the chat: no settings sheet, project
    /// or task sheet, canvas sheet or voice conversation. Its pages are worded for the device the app runs on.
    static func makeTourPresenter(dependencies: AppDependencies, router: AppRouter, lockPresenter: LockPresenter) -> TourPresenter {
        let conversationStore = dependencies.conversationStore
        return TourPresenter(dependencies: TourPresenter.Dependencies(
            store: dependencies.tourStore,
            launch: dependencies.tourLaunch,
            pages: TourPages.all(for: .current),
            hasConversations: { !conversationStore.conversations.isEmpty },
            isChatClear: {
                !lockPresenter.viewModel.isLocked
                    // Settings in a window of their own leave the chat free.
                    && (router.usesSettingsWindow || !router.isSettingsPresented)
                    && router.projectSheet == nil
                    && router.taskSheet == nil
                    && !router.isCanvasSheetPresented
                    && !router.isVoicePresented
            }
        ))
    }

    /// The tour's sheet has gone, by one of its buttons or by a swipe.
    func tourSheetDidDismiss() {
        tourPresenter.sheetDidDismissAction()
    }
}

// MARK: - TourPresenterDelegate

extension AppCoordinator: TourPresenterDelegate {
    func tourPresenterDidRequestPresentation(_ presenter: TourPresenter) {
        router.isSidebarOpen = false
        router.isTourPresented = true
    }

    func tourPresenterDidFinish(_ presenter: TourPresenter) {
        router.closeTour()
    }
}
