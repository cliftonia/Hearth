import HearthDomain
import SwiftUI

/// The key that lets the app ask how much of the cloud plan is used: a field for a new key, never filled with the
/// saved one, the buttons that keep or forget it, the way to the page where a key is made, and how the last asking
/// with it went. The key is hidden as it is typed; the eye beside the field shows it, to check it, and hides it again.
struct CloudKeyField: View {
    /// Where a key is made, on the service's own site.
    private static let keysURL = URL(string: "https://ollama.com/settings/keys")

    let presenter: SettingsPresenter

    @State private var isShown = false

    var body: some View {
        @Bindable var viewModel = presenter.viewModel
        let hasKey = presenter.cloudUsageStore.hasKey
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: HearthSpacing.s8) {
                Text(Strings.cloudKeyTitle)
                    .font(.hearth(.caption))
                    .foregroundStyle(HearthColor.mute)
                    .accessibilityHidden(true)
                field(text: $viewModel.cloudKeyDraft, placeholder: hasKey ? Strings.syncTokenSavedPlaceholder : Strings.cloudKeyPlaceholder)
                buttons(draft: viewModel.cloudKeyDraft, hasKey: hasKey)
                createLink
            }
            .padding(.horizontal, HearthSpacing.s16)
            .padding(.vertical, HearthSpacing.s10)
            CheckResultLine(outcome: CheckResultLine.OutcomeKind(presenter.cloudKeyStatus))
        }
        .onAppear(perform: presenter.loadCloudKeyAction)
    }

    /// The hidden field and the plain one share a place, one of them unseen, so that neither is rebuilt as the eye
    /// is tapped.
    private func field(text: Binding<String>, placeholder: String) -> some View {
        HStack(spacing: HearthSpacing.s8) {
            ZStack {
                keyStyle(SecureField(placeholder, text: text))
                    .opacity(isShown ? 0 : 1)
                    .allowsHitTesting(!isShown)
                    .accessibilityHidden(isShown)
                keyStyle(TextField(placeholder, text: text))
                    .opacity(isShown ? 1 : 0)
                    .allowsHitTesting(isShown)
                    .accessibilityHidden(!isShown)
            }
            IconButton(systemImage: isShown ? "eye.slash" : "eye", label: isShown ? Strings.cloudKeyHide : Strings.cloudKeyShow) {
                isShown.toggle()
            }
        }
    }

    private func keyStyle(_ field: some View) -> some View {
        field
            .font(.hearth(.body))
            .foregroundStyle(HearthColor.ink)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .onSubmit { Task { await presenter.saveCloudKeyAction() } }
            .accessibilityLabel(Strings.cloudKeyTitle)
    }

    private func buttons(draft: String, hasKey: Bool) -> some View {
        HStack(spacing: HearthSpacing.s16) {
            Button(Strings.syncSaveToken) { Task { await presenter.saveCloudKeyAction() } }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel(Strings.syncSaveToken)
            Button(Strings.syncRemoveToken, role: .destructive, action: presenter.removeCloudKeyAction)
                .disabled(!hasKey)
                .accessibilityLabel(Strings.syncRemoveToken)
        }
        .font(.hearth(.subheadline).weight(.medium))
        .buttonStyle(.borderless)
    }

    /// Opens the service's own page for making a key, in the browser.
    @ViewBuilder private var createLink: some View {
        if let url = Self.keysURL {
            Link(destination: url) {
                HStack(spacing: HearthSpacing.s4) {
                    Text(Strings.cloudKeyCreate)
                    Image(systemName: "arrow.up.right.square")
                        .accessibilityHidden(true)
                }
                .font(.hearth(.subheadline).weight(.medium))
                .foregroundStyle(HearthColor.pine)
            }
            .accessibilityLabel(Strings.cloudKeyCreate)
        }
    }
}

private extension CheckResultLine.OutcomeKind {
    init(_ status: CloudKeyStatusKind) {
        switch status {
        case .idle:
            self = .idle
        case .checking:
            self = .checking
        case .works:
            self = .succeeded(Strings.cloudKeyWorks)
        case .saveFailed:
            self = .failed(Strings.cloudKeyFailed)
        case .failed(let failure):
            self = .failed(failure.words)
        }
    }
}
