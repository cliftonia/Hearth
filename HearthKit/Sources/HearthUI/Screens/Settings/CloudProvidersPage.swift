import HearthDomain
import SwiftUI

/// The cloud providers there are, each with how it stands, and what using one means for where messages go. A row
/// leads to the provider's own page. The lists of models are asked for afresh as the page opens and when it is pulled.
struct CloudProvidersPage: View {
    let presenter: SettingsPresenter
    let openAction: (SettingsPageKind) -> Void

    var body: some View {
        SettingsPage(title: Strings.cloudProviders) {
            SettingsCard(footer: Strings.cloudProvidersFooter) {
                ForEach(CloudProviderKind.allCases, id: \.self) { kind in
                    row(for: kind)
                    Hairline()
                        .padding(.leading, HearthSpacing.s16)
                        .opacity(kind == CloudProviderKind.allCases.last ? 0 : 1)
                }
            }
        }
        .refreshable { await presenter.refreshCloudProvidersAction() }
    }

    /// The provider's name and status, and beneath them why its models could not be listed, when they could not.
    private func row(for kind: CloudProviderKind) -> some View {
        let failure = presenter.cloudProviderFailure(kind)
        return VStack(alignment: .leading, spacing: HearthSpacing.s6) {
            SettingsStatusRow(title: presenter.cloudProviderName(kind), status: presenter.cloudProviderStatus(kind)) {
                openAction(.cloudProvider(kind))
            }
            Text(failure ?? "")
                .font(.hearth(.footnote))
                .foregroundStyle(HearthColor.danger)
                .folded(failure == nil)
        }
        .padding(.horizontal, HearthSpacing.s16)
        .padding(.vertical, HearthSpacing.s12)
    }
}
