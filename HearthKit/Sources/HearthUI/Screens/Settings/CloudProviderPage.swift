import HearthDomain
import SwiftUI

/// One cloud provider: its key, a test that lists its models, and for the custom provider its name and address.
///
/// The key is typed into a hidden field and is never shown again: once saved, the page says only that a key is
/// saved and its last four characters, with Replace and Remove beside them.
struct CloudProviderPage: View {
    let presenter: SettingsPresenter
    let kind: CloudProviderKind

    var body: some View {
        @Bindable var viewModel = presenter.viewModel
        let isCustom = kind == .custom
        let canSave = isCustom ? !viewModel.customProviderAddress.isEmpty : !viewModel.providerKeyDraft.isEmpty
        SettingsPage(title: presenter.cloudProviderName(kind)) {
            customCard(name: $viewModel.customProviderName, address: $viewModel.customProviderAddress)
                .folded(!isCustom)
            SettingsCard(footer: Strings.cloudProvidersFooter) {
                keySection(draft: $viewModel.providerKeyDraft, isReplacing: $viewModel.isReplacingProviderKey)
            }
            SettingsCard {
                SettingsActionRow(title: Strings.cloudProviderSave, systemImage: "checkmark") { Task { await presenter.saveCloudProviderAction(kind) } }
                    .disabled(!canSave)
                Hairline()
                    .padding(.leading, HearthSpacing.s16)
                SettingsActionRow(title: Strings.cloudProviderTest, systemImage: "network") { Task { await presenter.testCloudProviderAction(kind) } }
                    .disabled(!presenter.cloudProviderStore.isSetUp(kind) || viewModel.providerCheck == .checking)
                CheckResultLine(outcome: viewModel.providerCheck)
            }
            SettingsCard {
                Button(Strings.cloudProviderRemoveProvider, role: .destructive, action: presenter.removeCustomProviderAction)
                    .font(.hearth(.body))
                    .foregroundStyle(HearthColor.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, HearthSpacing.s16)
                    .padding(.vertical, HearthSpacing.s14)
                    .accessibilityLabel(Strings.cloudProviderRemoveProvider)
            }
            .folded(!isCustom || presenter.cloudProviderStore.custom == nil)
        }
        .onAppear { presenter.openCloudProviderAction(kind) }
        // A key half typed does not outlive the page it was typed on.
        .onDisappear { presenter.openCloudProviderAction(kind) }
    }

    /// The custom provider's name and address, and a warning while the address is one reached without encryption.
    private func customCard(name: Binding<String>, address: Binding<String>) -> some View {
        SettingsCard(footer: Strings.cloudProviderAddressFooter) {
            VStack(alignment: .leading, spacing: HearthSpacing.s2) {
                Text(Strings.cloudProviderName)
                    .font(.hearth(.caption))
                    .foregroundStyle(HearthColor.mute)
                    .accessibilityHidden(true)
                TextField(Strings.cloudProviderNamePlaceholder, text: name)
                    .font(.hearth(.body))
                    .foregroundStyle(HearthColor.ink)
                    .autocorrectionDisabled()
                    .accessibilityLabel(Strings.cloudProviderName)
            }
            .padding(.horizontal, HearthSpacing.s16)
            .padding(.vertical, HearthSpacing.s10)
            Hairline()
                .padding(.leading, HearthSpacing.s16)
            AddressFieldRow(title: Strings.cloudProviderAddress, text: address) {}
            Label(Strings.cloudProviderPlainWarning, systemImage: "exclamationmark.triangle.fill")
                .font(.hearth(.footnote))
                .foregroundStyle(HearthColor.danger)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, HearthSpacing.s16)
                .padding(.bottom, HearthSpacing.s12)
                .folded(!presenter.isCustomAddressPlain)
        }
    }

    /// The line that says a key is saved, with Replace and Remove; or, with no key or while one is being replaced,
    /// the hidden field for a new one. Both stay in the tree with one of them folded away.
    private func keySection(draft: Binding<String>, isReplacing: Binding<Bool>) -> some View {
        let saved = SettingsPresenter.savedKeyText(hint: presenter.cloudProviderStore.status(of: kind).keyHint)
        let isEditing = saved == nil || isReplacing.wrappedValue
        let title = kind == .custom ? Strings.cloudProviderKeyOptional : Strings.cloudProviderKeyTitle
        return VStack(alignment: .leading, spacing: HearthSpacing.s8) {
            Text(title)
                .font(.hearth(.caption))
                .foregroundStyle(HearthColor.mute)
                .accessibilityHidden(true)
            savedLine(saved ?? "", isReplacing: isReplacing)
                .folded(isEditing)
            SecureField(Strings.cloudKeyPlaceholder, text: draft)
                .font(.hearth(.body))
                .foregroundStyle(HearthColor.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit { Task { await presenter.saveCloudProviderAction(kind) } }
                .accessibilityLabel(title)
                .folded(!isEditing)
            Button(Strings.cancel) {
                draft.wrappedValue = ""
                isReplacing.wrappedValue = false
            }
            .font(.hearth(.subheadline).weight(.medium))
            .buttonStyle(.borderless)
            .accessibilityLabel(Strings.cancel)
            .folded(!isReplacing.wrappedValue)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, HearthSpacing.s16)
        .padding(.vertical, HearthSpacing.s10)
    }

    private func savedLine(_ saved: String, isReplacing: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: HearthSpacing.s8) {
            Label(saved, systemImage: "checkmark.circle.fill")
                .font(.hearth(.body))
                .foregroundStyle(HearthColor.ink)
            HStack(spacing: HearthSpacing.s16) {
                Button(Strings.cloudProviderReplace) { isReplacing.wrappedValue = true }
                    .accessibilityLabel(Strings.cloudProviderReplace)
                Button(Strings.cloudProviderRemove, role: .destructive) { presenter.removeCloudKeyAction(kind) }
                    .accessibilityLabel(Strings.cloudProviderRemove)
            }
            .font(.hearth(.subheadline).weight(.medium))
            .buttonStyle(.borderless)
        }
    }
}
