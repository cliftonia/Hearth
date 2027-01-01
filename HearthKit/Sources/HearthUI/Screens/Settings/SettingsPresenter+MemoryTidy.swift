import Foundation
import HearthDomain
import os

// Tidying the memories: the chosen model proposes a shorter list, the user is shown what would change, and only
// Apply changes anything. One request at a time, and none while memory is switched off.
extension SettingsPresenter {
    /// Whether there are enough memories to be worth tidying, and memory is on.
    var canTidyMemories: Bool {
        viewModel.isMemoryEnabled && memories.count >= MemoryTidy.minimumCount
    }

    /// Whether the Tidy button has its place on the page: while there is something to tidy, and while how the last
    /// tidying went is still being said.
    var showsMemoryTidy: Bool {
        viewModel.isMemoryEnabled && (canTidyMemories || viewModel.memoryTidy != .idle)
    }

    /// Whether the model is being asked, which is when the button is not to be used.
    var isTidyingMemories: Bool { viewModel.memoryTidy == .checking }

    /// Asks the model chosen in the chat for a tidier list and, if it proposes a change, shows it for approval.
    /// Nothing is changed here. A proposal that arrives after the memory page was left is dropped.
    func tidyMemoriesAction() async {
        guard canTidyMemories, !isTidyingMemories else {
            return
        }
        let settings = settingsStore.settings
        let models = dependencies.modelStore
        // The default model, and in its place only one the memories may go to (`ModelFallbackRule`).
        let chosen = ModelFallbackRule.model(
            chatID: nil,
            defaultID: settings.defaultModelID,
            offer: ModelFallbackRule.Offer(
                serverModels: models.serverModels,
                cloudModels: models.cloud.models,
                isServerConfigured: settings.ollamaURL != nil
            )
        )
        let sideModel = chosen.flatMap { chosen in
            SideRequestRule.model(
                for: chosen,
                isServerConfigured: settings.ollamaURL != nil,
                serverModels: models.serverModels,
                defaultID: settings.defaultModelID
            )
        }
        guard let model = sideModel else {
            finish(.failed(Strings.errorNoModel), at: \.memoryTidy)
            return
        }
        viewModel.memoryTidy = .checking
        do {
            guard let plan = try await dependencies.tidyPlan(memories, model, settings) else {
                finish(.succeeded(Strings.tidyNothing), at: \.memoryTidy)
                return
            }
            viewModel.memoryTidy = .idle
            if viewModel.path.contains(.memories) {
                viewModel.memoryTidyPlan = plan
            }
        } catch {
            logger.error("Tidying memories failed: \(error.localizedDescription, privacy: .public)")
            finish(.failed(ErrorViewConfiguration(from: error).message), at: \.memoryTidy)
        }
    }

    /// Makes the change the user approved, all of it or none of it: the store works out the list as it will stand
    /// and writes it once, so nothing a memory said is ever held nowhere.
    func applyMemoryTidyAction() async {
        guard let plan = viewModel.memoryTidyPlan else {
            return
        }
        cancelMemoryTidyAction()
        let isMade = await memoryStore.replace(removing: plan.removed, adding: plan.added)
        finish(isMade ? .succeeded(Strings.tidyDone) : .failed(Strings.tidyFailed), at: \.memoryTidy)
    }

    /// Closes the review and forgets the proposal, changing nothing. Also called when the sheet is swiped away.
    func cancelMemoryTidyAction() {
        viewModel.memoryTidyPlan = nil
    }

    /// Forgets how the last tidying went, as each time the settings open. A request on its way is left to finish.
    func resetMemoryTidy() {
        cancelMemoryTidyAction()
        if !isTidyingMemories {
            viewModel.memoryTidy = .idle
        }
    }
}
