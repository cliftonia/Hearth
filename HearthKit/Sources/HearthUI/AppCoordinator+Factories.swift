import Accessibility
import HearthDomain
import SwiftUI
import UIKit

// How the presenters that need the most are built from what the app holds.
extension AppCoordinator {
    static func makeChatPresenter(dependencies: AppDependencies, router: AppRouter, lockPresenter: LockPresenter) -> ChatPresenter {
        let syncStore = dependencies.syncStore
        return ChatPresenter(dependencies: ChatPresenter.Dependencies(
            chat: dependencies.chat,
            speech: dependencies.speech,
            image: dependencies.image,
            research: dependencies.research,
            dictation: dependencies.dictation,
            notifications: dependencies.notifications,
            photoLibrary: dependencies.photoLibrary,
            settingsStore: dependencies.settingsStore,
            modelStore: dependencies.modelStore,
            conversationStore: dependencies.conversationStore,
            memoryStore: dependencies.memoryStore,
            projectStore: dependencies.projectStore,
            promptStore: dependencies.promptStore,
            personaStore: dependencies.personaStore,
            cloudUsageStore: dependencies.cloudUsageStore,
            isLocked: { lockPresenter.viewModel.isLocked },
            isOnScreen: { router.isSceneActive },
            announce: { AccessibilityNotification.Announcement($0).post() },
            isVoiceOverRunning: { UIAccessibility.isVoiceOverRunning },
            isSyncOn: { syncStore.settings.isActive },
            now: dependencies.now,
            clipboard: dependencies.clipboard,
            chatFiles: .live()
        ))
    }

    static func makeSettingsPresenter(dependencies: AppDependencies, chatPresenter: ChatPresenter) -> SettingsPresenter {
        let fetchModels = dependencies.fetchModels
        return SettingsPresenter(dependencies: SettingsPresenter.Dependencies(
            settingsStore: dependencies.settingsStore,
            memoryStore: dependencies.memoryStore,
            promptStore: dependencies.promptStore,
            personaStore: dependencies.personaStore,
            profileStore: dependencies.profileStore,
            modelStore: dependencies.modelStore,
            cloudUsageStore: dependencies.cloudUsageStore,
            meaningSearch: dependencies.meaningSearch,
            tidyPlan: { [chat = dependencies.chat] in try await chat.tidyPlan(for: $0, model: $1, settings: $2) },
            speech: dependencies.speech,
            image: dependencies.image,
            eraser: dependencies.eraser,
            importChats: { try await dependencies.chatImport.importChatGPT(from: $0) },
            authentication: dependencies.authentication,
            notifications: dependencies.notifications,
            fetchModels: { settings in
                guard let baseURL = settings.ollamaURL else {
                    throw ChatError.serverNotConfigured
                }
                return try await fetchModels(baseURL).count
            },
            quietChat: { await chatPresenter.quietAction() },
            sync: SettingsPresenter.SyncControls(
                store: dependencies.syncStore,
                syncNow: { await dependencies.syncScheduler.syncNow() },
                check: { url, token in await dependencies.sync.check(url, token: token) },
                settingsChanged: { dependencies.syncScheduler.settingsChanged() }
            ),
            announce: { AccessibilityNotification.Announcement($0).post() },
            now: dependencies.now
        ))
    }

    /// The voice conversation speaks through the chat: each thing said is a turn of the open chat.
    static func makeVoicePresenter(dependencies: AppDependencies, chatPresenter: ChatPresenter) -> VoicePresenter {
        let settingsStore = dependencies.settingsStore
        return VoicePresenter(dependencies: VoicePresenter.Dependencies(
            dictation: dependencies.dictation,
            speech: dependencies.speech,
            camera: dependencies.camera,
            settings: { settingsStore.settings },
            modelName: { chatPresenter.viewModel.selectedModel?.displayName ?? "" },
            modelCanSee: { chatPresenter.viewModel.selectedModel?.canSee == true },
            // A picture from the camera is prepared exactly as an attached photo is.
            prepareFrame: { PhotoLoader.downscaledJPEG(from: $0) },
            runTurn: { words, frameJPEG, onDelta in
                await chatPresenter.submit(text: words, imagesJPEG: frameJPEG.map { [$0] } ?? [], style: .voice, onDelta: onDelta)
            },
            stopTurn: { await chatPresenter.stopAction() }
        ))
    }
}
