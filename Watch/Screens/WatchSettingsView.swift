import SwiftUI

/// The settings: who answers, in which of the watch's voices, and how fast.
struct WatchSettingsView: View {
    let presenter: WatchPresenter

    var body: some View {
        @Bindable var viewModel = presenter.viewModel
        NavigationStack {
            List {
                if !viewModel.modelNames.isEmpty {
                    Picker(WatchStrings.model, selection: $viewModel.modelName) {
                        ForEach(viewModel.modelNames, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    .pickerStyle(.navigationLink)
                }
                if viewModel.phoneVoiceName.isEmpty {
                    Picker(WatchStrings.voice, selection: $viewModel.voiceID) {
                        Text(WatchStrings.voiceDefault).tag("")
                        ForEach(viewModel.voices) { voice in
                            Text(voice.name).tag(voice.id)
                        }
                    }
                    .pickerStyle(.navigationLink)
                } else {
                    LabeledContent(WatchStrings.voice, value: viewModel.phoneVoiceName)
                        .accessibilityHint(WatchStrings.voiceFromPhone)
                }
                Picker(WatchStrings.speed, selection: $viewModel.speed) {
                    ForEach(WatchSpeedKind.allCases) { speed in
                        Text(speedName(speed)).tag(speed)
                    }
                }
                .pickerStyle(.navigationLink)
                Text(WatchStrings.settingsFootnote)
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(WatchColor.mute)
                    .listRowBackground(Color.clear)
            }
            .navigationTitle(WatchStrings.settings)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: presenter.closeSettingsAction) {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(WatchStrings.close)
                }
            }
        }
        .onChange(of: viewModel.modelName) { _, name in
            Task { await presenter.chooseModelAction(name) }
        }
        .onChange(of: viewModel.voiceID) { _, voiceID in
            presenter.chooseVoiceAction(voiceID)
        }
        .onChange(of: viewModel.speed) { _, speed in
            presenter.chooseSpeedAction(speed)
        }
    }

    private func speedName(_ speed: WatchSpeedKind) -> String {
        switch speed {
        case .slow:
            WatchStrings.speedSlow
        case .normal:
            WatchStrings.speedNormal
        case .fast:
            WatchStrings.speedFast
        }
    }
}
