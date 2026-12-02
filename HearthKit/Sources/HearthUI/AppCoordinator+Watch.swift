import Foundation
import HearthDomain
import HearthWatchLink
import UIKit

// MARK: - The watch

extension AppCoordinator {
    /// How many conversations the watch is told of: as many as a wrist is likely to scroll through.
    private static let watchSessionLimit = 12

    /// Builds what answers the watch. Its conversation is the one the chat screen shows, so what is said on the
    /// wrist is there to read on the phone afterwards.
    static func makeWatchRelay(dependencies: AppDependencies, chatPresenter: ChatPresenter) -> WatchRelay {
        let conversationStore = dependencies.conversationStore
        let (speech, settingsStore) = (dependencies.speech, dependencies.settingsStore)
        let chat = WatchRelay.Chat(
            // Woken by the watch, the app has no chat screen to have read these.
            loadSaved: {
                if conversationStore.conversations.isEmpty {
                    await chatPresenter.loadSavedData()
                }
            },
            loadModels: {
                if chatPresenter.models.isEmpty {
                    await chatPresenter.refreshModelsAction()
                }
            },
            status: {
                var status = watchStatus(conversations: conversationStore.conversations, chatPresenter: chatPresenter)
                status.voiceName = settingsStore.settings.speechURL == nil ? "" : settingsStore.settings.voice
                return status
            },
            newChat: { await chatPresenter.newChatAction() },
            openChat: { id in
                guard let uuid = UUID(uuidString: id), conversationStore.conversation(for: Conversation.ID(uuid)) != nil else {
                    return false
                }
                await chatPresenter.selectConversationAction(Conversation.ID(uuid))
                return true
            },
            chooseModel: { name in
                if let model = chatPresenter.models.first(where: { $0.displayName == name }) {
                    chatPresenter.selectModelAction(model)
                }
            },
            runTurn: { words, onDelta in
                await chatPresenter.submit(text: words, style: .voice, onDelta: onDelta)
            },
            stopTurn: { await chatPresenter.stopAction() },
            voice: { sentence in
                // Without a speech server, or if it fails, the watch speaks the sentence in a voice of its own.
                try? await speech.synthesize(sentence: sentence, settings: settingsStore.settings)
            }
        )
        return WatchRelay(dependencies: WatchRelay.Dependencies(
            link: dependencies.watchLink,
            transcription: dependencies.recordingTranscription,
            chat: chat,
            holdBackgroundTime: holdBackgroundTime
        ))
    }

    /// Asks the system for time to finish answering while the app is in the background. The closure returned gives
    /// the time back; so does the system calling it in, or the app would be stopped for keeping it.
    private static func holdBackgroundTime() -> @MainActor () -> Void {
        let application = UIApplication.shared
        var identifier = UIBackgroundTaskIdentifier.invalid
        let giveBack: @MainActor () -> Void = {
            application.endBackgroundTask(identifier)
            identifier = .invalid
        }
        identifier = application.beginBackgroundTask(withName: "Answering the watch") {
            MainActor.assumeIsolated(giveBack)
        }
        return giveBack
    }

    /// The conversations that have something in them, latest first, and the models there are to choose from.
    static func watchStatus(conversations: [Conversation], chatPresenter: ChatPresenter) -> WatchStatus {
        let sessions = conversations
            .filter { !$0.messages.isEmpty }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(watchSessionLimit)
            .map { conversation in
                WatchSession(
                    id: conversation.id.rawValue.uuidString,
                    title: conversation.title.isEmpty ? Strings.newChat : conversation.title,
                    updatedAt: conversation.updatedAt
                )
            }
        return WatchStatus(
            sessions: Array(sessions),
            modelNames: chatPresenter.models.map(\.displayName),
            modelName: chatPresenter.viewModel.selectedModel?.displayName ?? ""
        )
    }
}
