import HearthDomain
import SwiftUI

/// What is remembered about the user: the switch, a memory added by hand, the list, tidying it once it has grown,
/// and forgetting everything.
/// A memory is deleted by swiping it, from its menu (touch and hold, or a secondary click on a Mac), or with Edit.
struct MemoryPage: View {
    let presenter: SettingsPresenter

    var body: some View {
        @Bindable var viewModel = presenter.viewModel
        let memories = presenter.memories
        SettingsListPage(
            title: Strings.memory,
            items: memories,
            emptyText: Strings.noMemories,
            deleteAction: presenter.deleteMemoryAction,
            header: { entrySections },
            row: { memory in
                Text(memory.text)
                    .font(.hearth(.body))
                    .foregroundStyle(HearthColor.ink)
            },
            trailer: {
                // Left out, not hidden, while there is too little to tidy, as the line of an empty list is.
                if presenter.showsMemoryTidy {
                    MemoryTidySection(presenter: presenter)
                }
                Section {
                    Button(Strings.clearMemories, role: .destructive) { viewModel.isConfirmingClearMemories = true }
                        .foregroundStyle(memories.isEmpty ? HearthColor.mute : HearthColor.danger)
                        .disabled(memories.isEmpty)
                        .accessibilityLabel(Strings.clearMemories)
                }
            }
        )
        .sheet(item: $viewModel.memoryTidyPlan) { plan in
            MemoryTidySheet(plan: plan, presenter: presenter)
        }
        .confirmationDialog(Strings.clearMemoriesQuestion, isPresented: $viewModel.isConfirmingClearMemories, titleVisibility: .visible) {
            Button(Strings.clearMemories, role: .destructive) {
                Haptics.play(.warning)
                Task { await presenter.clearMemoriesAction() }
            }
            Button(Strings.cancel, role: .cancel) {}
        }
    }

    /// The switch, and the field that adds a memory by hand.
    @ViewBuilder private var entrySections: some View {
        @Bindable var viewModel = presenter.viewModel
        Section {
            Toggle(Strings.memoryToggle, isOn: $viewModel.isMemoryEnabled)
                .font(.hearth(.body))
                .onChange(of: viewModel.isMemoryEnabled) { presenter.keepAction() }
                .accessibilityLabel(Strings.memoryToggle)
        } footer: {
            Text(Strings.memoryFooter)
        }
        Section {
            TextField(Strings.memoryPlaceholder, text: $viewModel.newMemoryText, axis: .vertical)
                .lineLimit(1...3)
                .accessibilityLabel(Strings.addMemory)
            Button(Strings.addMemory) { Task { await presenter.addMemoryAction() } }
                .foregroundStyle(HearthColor.pine)
                .disabled(viewModel.newMemoryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel(Strings.addMemory)
        } footer: {
            Text(Strings.memoryListFooter)
        }
    }

    /// How editing stands once the list has changed: an emptied list has nothing left to edit, so editing ends.
    nonisolated static func editMode(_ mode: EditMode, whenListIsEmpty isEmpty: Bool) -> EditMode {
        isEmpty ? .inactive : mode
    }
}
