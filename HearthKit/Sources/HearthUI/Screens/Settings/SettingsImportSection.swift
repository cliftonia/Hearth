import SwiftUI
import UniformTypeIdentifiers

/// Bringing chats in from a ChatGPT data export, just above erasing: the row puts up the system's file picker, and
/// how the import went is said beneath it. While a file is being read the row shows a spinner and cannot be used.
struct SettingsImportSection: View {
    let presenter: SettingsPresenter

    var body: some View {
        @Bindable var viewModel = presenter.viewModel
        let state = viewModel.chatImport
        Section {
            Button(action: presenter.chooseImportFileAction) {
                HStack(spacing: HearthSpacing.s12) {
                    VStack(alignment: .leading, spacing: HearthSpacing.s2) {
                        Text(Strings.importChatGPT)
                            .font(.hearth(.body))
                            .foregroundStyle(state == .checking ? HearthColor.mute : HearthColor.ink)
                        Text(Strings.importChatGPTDetail)
                            .font(.hearth(.footnote))
                            .foregroundStyle(HearthColor.mute)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ProgressView()
                        .controlSize(.small)
                        .opacity(state == .checking ? 1 : 0)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(state == .checking)
            .accessibilityLabel(Strings.importChatGPT)
            .accessibilityHint(Strings.importChatGPTDetail)
            .accessibilityValue(state == .checking ? Strings.importWorking : "")
        } footer: {
            VStack(alignment: .leading, spacing: HearthSpacing.s8) {
                Text(Strings.importFooter)
                OutcomeLabel(outcome: state, checkingText: Strings.importWorking)
                    .folded(state == .idle)
            }
        }
        .fileImporter(isPresented: $viewModel.isChoosingImportFile, allowedContentTypes: [.json]) { picked in
            Task { await presenter.importPickedAction(picked) }
        }
    }
}
