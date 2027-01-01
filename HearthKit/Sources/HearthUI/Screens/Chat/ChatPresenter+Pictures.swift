import Foundation
import HearthDomain
import UIKit

// Making, changing and enlarging pictures. The picture server does this work; the chat model takes no part.
extension ChatPresenter {
    /// How much a finished picture is compressed for keeping. Enlarged pictures are big, and this keeps them sharp.
    private static let pictureQuality: CGFloat = 0.9

    /// Turns picture mode on or off. While it is on, what is sent asks for a picture, and the menu at the top
    /// offers the picture models in place of the chat models.
    func togglePictureModeAction() {
        viewModel.isPictureMode.toggle()
        guard viewModel.isPictureMode else {
            return
        }
        // A message asks for a picture or for research, never both.
        viewModel.isResearchMode = false
        // Asking what the server offers also wakes it, so the first picture comes sooner.
        Task {
            do {
                viewModel.pictureModels = try await dependencies.image.capabilities(settings: settings).models
            } catch {
                logger.error("Listing the picture models failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// The model new pictures are made with: the one chosen if the server has it, otherwise the preferred one of those
    /// it offers.
    var selectedPictureModel: ImageModelKind? {
        ImageModelKind.resolved(chosen: settings.imageModel, among: viewModel.pictureModels)
    }

    /// Chooses the model new pictures are made with, and remembers it.
    func selectPictureModelAction(_ model: ImageModelKind) {
        do {
            try dependencies.settingsStore.update(settings.choosing(imageModel: model))
        } catch {
            logger.error("Remembering the picture model failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Puts back the picture that another attempt was to replace, if that attempt failed or was stopped and left
    /// nothing in its place.
    ///
    /// The attempt may have been stopped by another chat being opened. The picture is then put back in the saved
    /// copy of its own chat, and the chat now open is left as it is.
    ///
    /// - Parameter id: The chat the picture belongs to.
    func restore(_ previous: Message?, in id: Conversation.ID) async {
        let isOpen = viewModel.conversation.id == id
        let conversation = isOpen ? viewModel.conversation : dependencies.conversationStore.conversation(for: id)
        guard let previous, let conversation, conversation.messages.last?.role == .user else {
            return
        }
        let restored = conversation.updating(messages: conversation.messages + [previous])
        if isOpen {
            viewModel.conversation = restored
        }
        await save(restored)
    }

    /// Adds the user's message and answers it with a picture: a new one from its words, or its photo changed or enlarged.
    ///
    /// - Parameter previous: The picture this one is another attempt at, whose bookmark it takes with it.
    func submitPicture(_ message: Message, replacing previous: Message? = nil) async {
        await stopDictation()
        await stopSpeaking()
        // Words that carry on from the last picture, like "make it photorealistic", change that picture.
        let previousPicture = viewModel.conversation.messages.last(where: \.isPicture)?.imagesJPEG.first
        let request = ImageRequestPlanner().request(text: message.text, imagesJPEG: message.imagesJPEG, previousPictureJPEG: previousPicture)
        let reply = Message(role: .assistant, text: "", bookmarkedAt: previous?.bookmarkedAt)
        let conversation = viewModel.conversation
        // A chat that begins with a photo and no words is still given a name.
        let title = conversation.messages.isEmpty ? (message.text.isEmpty ? Strings.picture : Conversation.provisionalTitle(from: message.text)) : nil
        viewModel.conversation = conversation.updating(title: title, messages: conversation.messages + [message, reply], updatedAt: dependencies.now())
        beginTurn()
        viewModel.pictureStatus = Self.status(for: request)
        backgroundActivity.begin(named: "Picture")
        await runTurn(replyID: reply.id) {
            await self.makePicture(request, replyID: reply.id)
        } settle: {
            self.viewModel.pictureStatus = nil
        }
    }

    /// Has the picture made and puts it into the reply, with a line saying how it was made and how long it took.
    private func makePicture(_ request: ImageRequest, replyID: Message.ID) async {
        let startedAt = dependencies.now()
        do {
            let png = try await dependencies.image.make(request, settings: settings) { [weak self] progress in
                Task { @MainActor in self?.showPictureProgress(progress, for: request) }
            }
            guard let jpeg = UIImage(data: png)?.jpegData(compressionQuality: Self.pictureQuality) else {
                throw ImageError.failed(message: "")
            }
            let seconds = max(1, Int(dependencies.now().timeIntervalSince(startedAt).rounded()))
            guard let reply = viewModel.conversation.messages.first(where: { $0.id == replyID }) else {
                return
            }
            let finished = Message(
                id: reply.id,
                role: .assistant,
                text: Self.caption(for: request, seconds: seconds),
                imagesJPEG: [jpeg],
                bookmarkedAt: reply.bookmarkedAt,
                createdAt: reply.createdAt
            )
            viewModel.conversation = viewModel.conversation.replacing(finished)
        } catch is CancellationError {
            // Stopped by the user; the empty reply is removed by the caller.
        } catch {
            logger.error("Making a picture failed: \(error.localizedDescription, privacy: .public)")
            showError(ErrorViewConfiguration(from: error))
        }
    }

    /// Says that the picture is waiting its turn, or what is being done to it, while it is still on its way.
    private func showPictureProgress(_ progress: ImageProgress, for request: ImageRequest) {
        guard viewModel.pictureStatus != nil else {
            return
        }
        switch progress {
        case .waiting(let ahead):
            viewModel.pictureStatus = Strings.pictureWaiting(ahead: ahead)
        case .working:
            viewModel.pictureStatus = Self.status(for: request)
        }
    }

    private static func status(for request: ImageRequest) -> String {
        switch request {
        case .create:
            Strings.pictureCreating
        case .edit:
            Strings.pictureChanging
        case .enlarge:
            Strings.pictureEnlarging
        }
    }

    private static func caption(for request: ImageRequest, seconds: Int) -> String {
        switch request {
        case .create:
            Strings.pictureCreated(seconds: seconds)
        case .edit:
            Strings.pictureChanged(seconds: seconds)
        case .enlarge:
            Strings.pictureEnlarged(seconds: seconds)
        }
    }
}

extension Message {
    /// Whether this is a reply that carries a picture the app made.
    var isPicture: Bool {
        role == .assistant && !imagesJPEG.isEmpty
    }
}

// Keeping a picture the app made.
extension ChatPresenter {
    /// Adds a picture from a reply to the photo library, telling the user if it could not be added.
    ///
    /// - Returns: Whether the picture was added, so the view can confirm it.
    func savePictureAction(_ pictureJPEG: Data) async -> Bool {
        do {
            try await dependencies.photoLibrary.savePicture(pictureJPEG)
            return true
        } catch PhotoLibraryErrorKind.notAllowed {
            logger.notice("Saving a picture was not allowed")
            showError(ErrorViewConfiguration(title: Strings.picture, message: Strings.pictureSaveNotAllowed, retryActionLabel: nil))
        } catch {
            logger.error("Saving a picture failed: \(error.localizedDescription, privacy: .public)")
            showError(ErrorViewConfiguration(title: Strings.picture, message: Strings.pictureSaveFailed, retryActionLabel: nil))
        }
        return false
    }
}
