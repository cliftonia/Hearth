import Foundation
import HearthDomain

// Searching the chats by what they mean: the switch, the embedding model it is made with, how much of the chats
// has been read, and clearing what was read.
extension SettingsPresenter {
    /// The embedding models to choose from: those the chat server has, and before them the one chosen, if the
    /// server no longer lists it.
    var embeddingModels: [String] {
        let listed = dependencies.meaningSearch.models ?? []
        let chosen = viewModel.embeddingModel
        return chosen.isEmpty || listed.contains(chosen) ? listed : [chosen] + listed
    }

    /// Why there is no model to choose, said in place of the choice: the server has none, or did not answer.
    var embeddingModelsNote: String {
        dependencies.meaningSearch.models == nil ? Strings.meaningSearchNoServer : Strings.meaningSearchNoModels
    }

    /// Whether the switch can be thrown: it can always be switched off, and on only with a model to read with.
    var canSwitchMeaningSearch: Bool {
        viewModel.isMeaningSearchEnabled || !embeddingModels.isEmpty
    }

    /// Whether the choice of model shows: only while searching by meaning is on and a model is chosen, as it is
    /// from the moment it is switched on. Switched off with none chosen, a menu would have nothing to show.
    var showsEmbeddingModelPicker: Bool {
        viewModel.isMeaningSearchEnabled && !viewModel.embeddingModel.isEmpty
    }

    /// "1,240 of 3,010 messages read", or that none has been read yet.
    var meaningIndexLine: String {
        guard let progress = dependencies.meaningSearch.progress else {
            return Strings.meaningIndexNotStarted
        }
        return Strings.meaningIndexProgress(number: progress.read, total: progress.total)
    }

    /// "On · 1,240 of 3,010 messages read", "Off", or that a model is needed.
    var meaningSearchStatus: String {
        guard viewModel.isMeaningSearchEnabled else {
            return Strings.settingsOff
        }
        guard !viewModel.embeddingModel.isEmpty else {
            return Strings.meaningSearchNeedsModel
        }
        return Strings.meaningSearchOn(progress: meaningIndexLine)
    }

    /// Asks the chat server which embedding models it has, as the page opens and when the server's address changes.
    func loadEmbeddingModelsAction() async {
        await dependencies.meaningSearch.loadModels()
    }

    /// The switch was thrown or another model chosen. Switched on with no model chosen, the first the server has
    /// is taken. The choice is kept at once; switched off, the index is deleted, and otherwise the chats are read.
    func meaningSearchChangedAction() async {
        if viewModel.isMeaningSearchEnabled, viewModel.embeddingModel.isEmpty {
            viewModel.embeddingModel = embeddingModels.first ?? ""
        }
        keepAction()
        await dependencies.meaningSearch.settingsChanged()
    }

    /// Deletes the index. While searching by meaning is on, it is made again in the background.
    func clearMeaningIndexAction() async {
        await dependencies.meaningSearch.clear()
    }
}
