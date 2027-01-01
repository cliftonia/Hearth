import HearthDomain
import SwiftUI

/// The Tidy button of the memory page, with how the last tidying went said beneath it. While the model is being
/// asked the row shows a spinner and cannot be used.
struct MemoryTidySection: View {
    let presenter: SettingsPresenter

    var body: some View {
        let state = presenter.viewModel.memoryTidy
        let isUsable = presenter.canTidyMemories && state != .checking
        Section {
            Button(action: { Task { await presenter.tidyMemoriesAction() } }, label: {
                HStack(spacing: HearthSpacing.s12) {
                    Text(Strings.tidyMemories)
                        .font(.hearth(.body))
                        .foregroundStyle(isUsable ? HearthColor.pine : HearthColor.mute)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ProgressView()
                        .controlSize(.small)
                        .opacity(state == .checking ? 1 : 0)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            })
            .buttonStyle(.plain)
            .disabled(!isUsable)
            .accessibilityLabel(Strings.tidyMemories)
            .accessibilityValue(state == .checking ? Strings.tidyWorking : "")
        } footer: {
            VStack(alignment: .leading, spacing: HearthSpacing.s8) {
                Text(Strings.tidyMemoriesFooter)
                // Only how it ended is said here: while the model is asked, the spinner in the row says so.
                OutcomeLabel(outcome: state)
                    .folded(state == .idle || state == .checking)
            }
        }
    }
}

/// Shows what tidying would change, for the user to approve: the memories that would go, struck through and marked
/// Removed, the notes that would be added, marked New, and how many stay as they are. Apply makes the change;
/// Cancel, or swiping the sheet away, changes nothing.
struct MemoryTidySheet: View {
    let plan: MemoryTidyPlan
    let presenter: SettingsPresenter

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let removed = plan.removed
        let added = plan.added
        NavigationStack {
            Form {
                // A section of a list keeps its room however little is in it, so an empty one is left out.
                if !removed.isEmpty {
                    Section {
                        ForEach(removed) { memory in
                            noteRow(memory.text, isRemoved: true)
                        }
                    }
                }
                if !added.isEmpty {
                    Section {
                        ForEach(added, id: \.self) { note in
                            noteRow(note, isRemoved: false)
                        }
                    }
                }
                Section {
                    Text(Strings.tidyUnchanged(number: plan.unchangedCount))
                        .font(.hearth(.body))
                        .foregroundStyle(HearthColor.mute)
                } footer: {
                    Text(Strings.tidyReviewFooter)
                }
            }
            .scrollContentBackground(.hidden)
            .background(HearthColor.paper)
            .navigationTitle(Strings.tidyMemories)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(Strings.cancel, action: presenter.cancelMemoryTidyAction)
                        .foregroundStyle(HearthColor.mute)
                        .accessibilityLabel(Strings.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(Strings.tidyApply) { Task { await presenter.applyMemoryTidyAction() } }
                        .fontWeight(.semibold)
                        .foregroundStyle(HearthColor.pine)
                        .accessibilityLabel(Strings.tidyApply)
                }
            }
        }
        .tint(HearthColor.pine)
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    /// One note under its mark: Removed over a memory that would go, New over one that would be added. VoiceOver
    /// reads the two as one.
    private func noteRow(_ text: String, isRemoved: Bool) -> some View {
        VStack(alignment: .leading, spacing: HearthSpacing.s4) {
            Text(isRemoved ? Strings.tidyRemoved : Strings.tidyNew)
                .font(.hearth(.caption))
                .fontWeight(.semibold)
                .foregroundStyle(isRemoved ? HearthColor.danger : HearthColor.pine)
            Text(text)
                .font(.hearth(.body))
                .strikethrough(isRemoved)
                .foregroundStyle(isRemoved ? HearthColor.mute : HearthColor.ink)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isRemoved ? Strings.tidyRemovedLabel(text) : Strings.tidyNewLabel(text))
    }
}
