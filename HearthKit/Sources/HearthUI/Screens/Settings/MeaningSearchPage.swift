import SwiftUI

/// Whether the chat list also finds chats by what they mean, which of the chat server's embedding models reads
/// them, how much has been read, and clearing what was read.
struct MeaningSearchPage: View {
    let presenter: SettingsPresenter

    var body: some View {
        @Bindable var viewModel = presenter.viewModel
        let models = presenter.embeddingModels
        SettingsPage(title: Strings.meaningSearch) {
            SettingsCard(footer: Strings.meaningSearchFooter) {
                SettingsSwitchRow(title: Strings.meaningSearch, isOn: $viewModel.isMeaningSearchEnabled)
                    .onChange(of: viewModel.isMeaningSearchEnabled) { Task { await presenter.meaningSearchChangedAction() } }
                    .disabled(!presenter.canSwitchMeaningSearch)
                    .accessibilityLabel(Strings.meaningSearch)
                if models.isEmpty {
                    Hairline()
                        .padding(.leading, HearthSpacing.s16)
                    Text(presenter.embeddingModelsNote)
                        .font(.hearth(.subheadline))
                        .foregroundStyle(HearthColor.mute)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, HearthSpacing.s16)
                        .padding(.vertical, HearthSpacing.s12)
                } else if presenter.showsEmbeddingModelPicker {
                    // Left out, not folded, while there is no model for the menu to show as chosen.
                    Hairline()
                        .padding(.leading, HearthSpacing.s16)
                    modelPicker(selection: $viewModel.embeddingModel, models: models)
                }
            }
            SettingsCard(header: Strings.meaningIndexHeader, footer: Strings.meaningIndexFooter) {
                Text(presenter.meaningIndexLine)
                    .font(.hearth(.body))
                    .foregroundStyle(HearthColor.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, HearthSpacing.s16)
                    .padding(.vertical, HearthSpacing.s12)
                Hairline()
                    .padding(.leading, HearthSpacing.s16)
                SettingsActionRow(title: Strings.meaningIndexClear, systemImage: "trash") {
                    Task { await presenter.clearMeaningIndexAction() }
                }
            }
            .folded(!viewModel.isMeaningSearchEnabled)
        }
        .task { await presenter.loadEmbeddingModelsAction() }
    }

    /// The embedding model, chosen from a menu of those the chat server has.
    private func modelPicker(selection: Binding<String>, models: [String]) -> some View {
        HStack(spacing: HearthSpacing.s12) {
            Text(Strings.meaningSearchModel)
                .font(.hearth(.body))
                .foregroundStyle(HearthColor.ink)
                .accessibilityHidden(true)
            Picker(Strings.meaningSearchModel, selection: selection) {
                ForEach(models, id: \.self) { model in
                    Text(model).tag(model)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .frame(maxWidth: .infinity, alignment: .trailing)
            .onChange(of: selection.wrappedValue) { Task { await presenter.meaningSearchChangedAction() } }
        }
        .padding(.horizontal, HearthSpacing.s16)
        .padding(.vertical, HearthSpacing.s8)
    }
}
