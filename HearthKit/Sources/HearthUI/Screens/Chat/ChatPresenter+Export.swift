import Foundation
import HearthDomain

// Sharing the open chat as a file, from Share in its menu: a web page that stands on its own, or that page printed
// as a PDF. Sharing it as text needs no file, and is `chatExport`.
extension ChatPresenter {
    /// Whether a file of the chat can be asked for: none is being made, and none is with the share sheet. Making
    /// another would empty the folder the shared one waits in.
    var canShareChatFile: Bool {
        !viewModel.isMakingChatFile && viewModel.sharedChatFile == nil
    }

    /// Makes the open chat's file and hands it to the share sheet. One file at a time; while one is being made or
    /// shared, asking again does nothing.
    ///
    /// The page is written away from the main actor, since a long chat with pictures takes a moment. Opening another
    /// chat gives the file up (`cancelChatFile`).
    func shareChatFileAction(_ kind: ChatFileKind) async {
        guard canShareChatFile else {
            return
        }
        let conversation = viewModel.conversation
        let now = dependencies.now()
        let task = Task {
            let outcome = await self.makeChatFile(kind, of: conversation, now: now)
            guard !Task.isCancelled else {
                // Given up while it was being written: the file is for a chat that is no longer open.
                if case .success(let file) = outcome {
                    await self.dependencies.chatFiles.remove(file)
                }
                return
            }
            self.chatFileTask = nil
            self.viewModel.isMakingChatFile = false
            switch outcome {
            case .success(let file):
                self.viewModel.sharedChatFile = file
            case .failure(let error):
                // Only what kind of error it was: its own words name the file, and so the chat's title.
                let failure = error as NSError
                self.logger.error("Making the chat's file failed: \(failure.domain, privacy: .public) \(failure.code, privacy: .public)")
                // The banner's retry asks for the last reply again, which is not what failed.
                self.showError(ErrorViewConfiguration(message: Strings.errorExportFailed, retryActionLabel: nil))
            }
        }
        chatFileTask = task
        viewModel.isMakingChatFile = true
        await task.value
    }

    /// Gives up the file being made, as when another chat is opened. A file already with the share sheet stays until
    /// the sheet closes.
    func cancelChatFile() {
        chatFileTask?.cancel()
        chatFileTask = nil
        viewModel.isMakingChatFile = false
    }

    /// Removes the shared file once the share sheet has closed, whatever was done with it.
    func chatFileShareEndedAction() async {
        guard let file = viewModel.sharedChatFile else {
            return
        }
        viewModel.sharedChatFile = nil
        await dependencies.chatFiles.remove(file)
    }

    /// The chat as a page, printed if a PDF was asked for, and written under a name made from the chat's title.
    private func makeChatFile(_ kind: ChatFileKind, of conversation: Conversation, now: Date) async -> Result<URL, any Error> {
        let files = dependencies.chatFiles
        let name = ExportFileName.stem(from: conversation.title, fallback: Strings.exportFileName) + "." + kind.fileExtension
        do {
            let html = await Self.page(of: conversation, now: now)
            try Task.checkCancellation()
            let data: Data
            switch kind {
            case .pdf:
                data = try await files.renderPDF(html)
            case .webPage:
                data = Data(html.utf8)
            }
            try Task.checkCancellation()
            return .success(try await files.write(data, name))
        } catch {
            return .failure(error)
        }
    }

    /// The chat written out as a web page, in the app's words and with dates as the user's region writes them. It is
    /// pure work, done off the main actor.
    private nonisolated static func page(of conversation: Conversation, now: Date) async -> String {
        let wording = ConversationHTMLExporter.Wording(
            userLabel: Strings.exportUser,
            assistantLabel: Strings.brand,
            untitled: Strings.newChat,
            sources: Strings.researchSources,
            picture: Strings.picture,
            pictureLeftOut: Strings.exportPictureLeftOut,
            date: { $0.formatted(date: .long, time: .shortened) },
            footer: { Strings.exportFooter(date: $0) },
            files: .app
        )
        return ConversationHTMLExporter(wording: wording).html(for: conversation, now: now)
    }
}
