import SwiftUI

/// A spoken conversation: the orb, what is going on, and the buttons to mute, to end and to change the settings.
struct WatchVoiceView: View {
    let presenter: WatchPresenter

    var body: some View {
        let viewModel = presenter.viewModel
        VStack(spacing: 6) {
            Button {
                Task { await presenter.interruptAction() }
            } label: {
                WatchOrb(state: viewModel.state, level: viewModel.level)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(WatchStrings.interrupt)
            Text(viewModel.caption.isEmpty ? stateName(viewModel.state) : viewModel.caption)
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(viewModel.caption.isEmpty ? WatchColor.ink : WatchColor.mute)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.updatesFrequently)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: presenter.settingsAction) {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel(WatchStrings.settings)
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Button {
                    Task { await presenter.muteAction() }
                } label: {
                    Image(systemName: microphoneSymbol(viewModel.state))
                }
                .accessibilityLabel(microphoneLabel(viewModel.state))
                Button {
                    Task { await presenter.endAction() }
                } label: {
                    Image(systemName: "xmark")
                        .foregroundStyle(.white)
                }
                .tint(WatchColor.dangerFill)
                .accessibilityLabel(WatchStrings.endSession)
            }
        }
    }

    private func stateName(_ state: WatchVoiceStateKind) -> String {
        switch state {
        case .connecting:
            WatchStrings.stateConnecting
        case .listening:
            WatchStrings.stateListening
        case .thinking:
            WatchStrings.stateThinking
        case .speaking:
            WatchStrings.stateSpeaking
        case .muted:
            WatchStrings.stateMuted
        case .unavailable:
            WatchStrings.stateUnavailable
        }
    }

    private func microphoneSymbol(_ state: WatchVoiceStateKind) -> String {
        switch state {
        case .muted:
            "mic.slash"
        case .unavailable:
            "arrow.clockwise"
        case .connecting, .listening, .thinking, .speaking:
            "mic"
        }
    }

    private func microphoneLabel(_ state: WatchVoiceStateKind) -> String {
        switch state {
        case .muted:
            WatchStrings.unmute
        case .unavailable:
            WatchStrings.tryAgain
        case .connecting, .listening, .thinking, .speaking:
            WatchStrings.mute
        }
    }
}
