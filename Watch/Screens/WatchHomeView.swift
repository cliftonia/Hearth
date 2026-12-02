import HearthWatchLink
import SwiftUI

/// The first screen: a button that starts talking, and the conversations that can be carried on.
struct WatchHomeView: View {
    let presenter: WatchPresenter

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                newSessionButton
                Text(WatchStrings.recents)
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .foregroundStyle(WatchColor.ink)
                    .padding(.top, 6)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)
                recents
            }
            .padding(.horizontal, 2)
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Text(WatchStrings.appName)
                    .font(.system(.title3, design: .serif, weight: .medium))
                    .foregroundStyle(WatchColor.ink)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: presenter.settingsAction) {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel(WatchStrings.settings)
            }
        }
    }

    private var newSessionButton: some View {
        Button {
            Task { await presenter.newSessionAction() }
        } label: {
            Label(WatchStrings.newSession, systemImage: "waveform")
                .font(.system(.body, design: .rounded, weight: .medium))
                .foregroundStyle(WatchColor.onPine)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(WatchColor.pine, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(WatchStrings.newSession)
    }

    @ViewBuilder private var recents: some View {
        let viewModel = presenter.viewModel
        if !viewModel.sessions.isEmpty {
            ForEach(viewModel.sessions) { session in
                WatchSessionRow(session: session) {
                    Task { await presenter.resumeAction(session) }
                }
            }
        } else {
            Text(notice(for: viewModel))
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(WatchColor.mute)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
        }
    }

    /// What stands in for the list while it is empty.
    private func notice(for viewModel: WatchViewModel) -> String {
        if viewModel.hasHeardFromPhone {
            WatchStrings.noRecents
        } else if viewModel.isPhoneOutOfReach {
            WatchStrings.phoneOutOfReach
        } else {
            WatchStrings.waitingForPhone
        }
    }
}

/// One conversation in the list: its title, and how long ago it was last touched.
private struct WatchSessionRow: View {
    let session: WatchSession
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.title)
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(WatchColor.ink)
                    .lineLimit(2)
                Text(session.updatedAt, format: .relative(presentation: .named))
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(WatchColor.mute)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(WatchColor.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
