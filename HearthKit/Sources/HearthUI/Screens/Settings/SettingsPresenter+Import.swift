import Foundation
import HearthDomain

// Bringing in the chats of a ChatGPT data export, from a file the user picks. The row cannot be used again while
// one file is being read, and how it went is said beneath the row and to VoiceOver.
extension SettingsPresenter {
    /// Whether a file is being read, which is when the row is not to be used.
    var isImportingChats: Bool { viewModel.chatImport == .checking }

    /// Puts up the file picker, unless a file is being read.
    func chooseImportFileAction() {
        guard !isImportingChats else {
            return
        }
        viewModel.isChoosingImportFile = true
    }

    /// The picker has closed with a file, or with the reason it could give none. Closing it without choosing
    /// calls nothing.
    func importPickedAction(_ picked: Result<URL, any Error>) async {
        switch picked {
        case .success(let url):
            await importChatsAction(from: url)
        case .failure(let error):
            logger.error("Choosing a file to import failed: \(error.localizedDescription, privacy: .public)")
            finish(.failed(Strings.importUnreadableFile), at: \.chatImport)
        }
    }

    /// Reads the export at the given address and adds its chats, then says how many. One file at a time. The work
    /// is kept as a task of the presenter's own, so that it can be given up before everything is erased.
    func importChatsAction(from url: URL) async {
        guard !isImportingChats else {
            return
        }
        viewModel.chatImport = .checking
        let task = Task { await importChats(from: url) }
        importTask = task
        await task.value
        importTask = nil
    }

    /// Gives up a file being read and waits for it to end, so that no chat comes in after everything has been
    /// erased.
    func settleImport() async {
        let task = importTask
        task?.cancel()
        await task?.value
    }

    /// Brings the chats in and says how it went. An import that was given up says nothing: the row is as it was
    /// before the file was chosen.
    private func importChats(from url: URL) async {
        do {
            finish(.succeeded(Self.importSummary(try await dependencies.importChats(url))), at: \.chatImport)
            // The chats that came in are read for searching by meaning.
            dependencies.meaningSearch.refresh()
        } catch let error as ChatImportError {
            finish(.failed(Self.importMessage(for: error)), at: \.chatImport)
        } catch is CancellationError {
            viewModel.chatImport = .idle
        } catch {
            finish(.failed(Strings.importUnreadableFile), at: \.chatImport)
        }
    }

    /// Forgets how the last import went, as each time the settings open. One still being read is left to finish.
    func resetChatImport() {
        if !isImportingChats {
            viewModel.chatImport = .idle
        }
    }

    /// How an import went, in a sentence for each thing worth saying: how many chats came in, and, only where there
    /// were any, how many were already here, how many could not be read, and that more are left in the file.
    static func importSummary(_ outcome: ChatImportInteractor.Outcome) -> String {
        var sentences = [Strings.imported(number: outcome.importedCount)]
        if outcome.alreadyHereCount > 0 {
            sentences.append(Strings.importAlreadyHere(number: outcome.alreadyHereCount))
        }
        if outcome.unreadableCount > 0 {
            sentences.append(Strings.importUnreadable(number: outcome.unreadableCount))
        }
        if outcome.isCapped {
            sentences.append(Strings.importCapped(number: ChatGPTImport.maximumConversations))
        }
        return sentences.joined(separator: " ")
    }

    /// Why an import failed, in plain words.
    private static func importMessage(for error: ChatImportError) -> String {
        switch error {
        case .unreadableFile:
            Strings.importUnreadableFile
        case .fileTooLarge:
            Strings.importFileTooLarge
        case .notAnExport:
            Strings.importNotAnExport
        case .saveFailed:
            Strings.importSaveFailed
        }
    }
}
