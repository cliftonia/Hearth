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
        let speech = dependencies.speech
        let settingsStore = dependencies.settingsStore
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
            chooseModel: { name, id in
                if let model = watchModel(id: id, name: name, among: chatPresenter.models, labels: chatPresenter.modelLabels) {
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

    /// The model the watch chose. Its full identifier settles it, since two providers may list a model of the same
    /// name; a watch whose app is older sends only the name it was shown, which is then looked for among the names
    /// the watch is given, and last among the short names.
    static func watchModel(id: String?, name: String, among models: [ChatModel], labels: [ChatModel.ID: String]) -> ChatModel? {
        if let id, let model = models.first(where: { $0.id.rawValue == id }) {
            return model
        }
        return models.first { labels[$0.id] == name } ?? models.first { $0.displayName == name }
    }

    /// The conversations that have something in them, latest first, and the models there are to choose from, each
    /// by a name that no other has and by its identifier.
    static func watchStatus(conversations: [Conversation], chatPresenter: ChatPresenter) -> WatchStatus {
        let labels = chatPresenter.modelLabels
        let name: (ChatModel) -> String = { labels[$0.id] ?? $0.displayName }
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
            modelNames: chatPresenter.models.map(name),
            modelName: chatPresenter.viewModel.selectedModel.map(name) ?? "",
            modelIDs: chatPresenter.models.map(\.id.rawValue)
        )
    }
}
