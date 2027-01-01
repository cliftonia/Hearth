import SwiftUI

/// Hearth on the wrist: talk to the models your iPhone can reach, and carry on the conversations it keeps.
@main
struct HearthWatchApp: App {
    @MainActor private static let presenter = WatchPresenter(dependencies: dependencies)

    @MainActor private static var dependencies: WatchPresenter.Dependencies {
        #if DEBUG
        if WatchSample.screen != nil {
            return WatchSample.dependencies()
        }
        #endif
        return WatchPresenter.Dependencies(link: .live(), recorder: .live(), speaker: .live(), preferences: .live(), makeTurnID: { UUID() })
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView(presenter: Self.presenter)
        }
    }
}

/// The first screen, with the conversation stacked on it and the settings shown over either.
private struct WatchRootView: View {
    let presenter: WatchPresenter

    var body: some View {
        @Bindable var viewModel = presenter.viewModel
        NavigationStack(path: $viewModel.path) {
            WatchHomeView(presenter: presenter)
                .navigationDestination(for: WatchRouteKind.self) { route in
                    switch route {
                    case .voice:
                        WatchVoiceView(presenter: presenter)
                    }
                }
        }
        .sheet(isPresented: $viewModel.isSettingsPresented) {
            WatchSettingsView(presenter: presenter)
        }
        .task {
            #if DEBUG
            await showSample()
            #endif
            await presenter.startAction()
        }
    }

    #if DEBUG
    /// Opens the screen the launch arguments ask for.
    private func showSample() async {
        switch WatchSample.screen {
        case "voice":
            Task { await presenter.newSessionAction() }
        case "settings":
            presenter.settingsAction()
        // swiftlint:disable:next no_default_case - the switch is over text from the launch arguments
        default:
            break
        }
    }
    #endif
}
