import Foundation
import HearthWatchLink
import os

/// Runs the watch app: the list of conversations, the settings, and a spoken conversation carried by the phone.
///
/// The conversation itself, listen, send, speak, listen again, is in `WatchPresenter+Voice`.
@MainActor
final class WatchPresenter {
    struct Dependencies {
        let link: WatchLinkProvider
        let recorder: WatchRecorderProvider
        let speaker: WatchSpeakerProvider
        let preferences: WatchPreferencesProvider
        /// Makes the identifier a turn is known by on both the watch and the phone.
        let makeTurnID: @MainActor () -> UUID
    }

    /// A sentence of a reply: its words, and its sound if the phone's speech server spoke it.
    struct Spoken {
        let text: String
        let audio: Data?
    }

    /// A reply on its way from the phone.
    struct Turn {
        let id: UUID
        /// Fed each sentence as it arrives, and finished when the reply is.
        let sentences: AsyncStream<Spoken>.Continuation
        /// The parts so far of a sentence whose sound comes in several messages.
        var clip = Data()
    }

    /// How long to wait before asking an unreachable phone again.
    private static let retryInterval: Duration = .seconds(3)

    let viewModel = WatchViewModel()
    let dependencies: Dependencies
    let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Hearth", category: "WatchPresenter")
    /// The listen, think, speak cycle, for as long as a conversation runs.
    var loopTask: Task<Void, Never>?
    var turn: Turn?
    /// Why the phone gave up on the turn just ended, if it did.
    var lastFailure: WatchFailureKind?
    /// The model the phone last said it uses, or was last told to use.
    var phoneModelName = ""
    /// Ends a turn the phone has gone quiet on.
    var patience: Task<Void, Never>?

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    /// Runs for as long as the app does: hears the phone, and keeps asking for the conversations until it answers.
    func startAction() async {
        viewModel.voices = dependencies.speaker.voices()
        viewModel.voiceID = dependencies.preferences.voiceID()
        viewModel.speed = dependencies.preferences.speed()
        async let listening: Void = listenToPhone()
        while !viewModel.hasHeardFromPhone, !Task.isCancelled {
            await refreshAction()
            try? await Task.sleep(for: Self.retryInterval)
        }
        await listening
    }

    /// Asks the phone for the latest conversations and models.
    func refreshAction() async {
        do {
            try await dependencies.link.send(.status)
            viewModel.isPhoneOutOfReach = false
        } catch {
            logger.error("The phone did not answer: \(error.localizedDescription, privacy: .public)")
            viewModel.isPhoneOutOfReach = true
        }
    }

    func settingsAction() {
        viewModel.isSettingsPresented = true
    }

    func closeSettingsAction() {
        viewModel.isSettingsPresented = false
    }

    /// Tells the phone of a model picked on the watch, by its identifier where the phone gave one, since two
    /// models may go by one name. A name the phone itself just reported is not sent back.
    func chooseModelAction(_ name: String) async {
        guard name != phoneModelName else {
            return
        }
        phoneModelName = name
        do {
            let index = viewModel.modelNames.firstIndex(of: name)
            let id = index.flatMap { viewModel.modelIDs.indices.contains($0) ? viewModel.modelIDs[$0] : nil }
            try await dependencies.link.send(.chooseModel(name: name, id: id))
        } catch {
            logger.error("The model could not be changed: \(error.localizedDescription, privacy: .public)")
            viewModel.isPhoneOutOfReach = true
        }
    }

    func chooseVoiceAction(_ voiceID: String) {
        viewModel.voiceID = voiceID
        dependencies.preferences.setVoiceID(voiceID)
    }

    func chooseSpeedAction(_ speed: WatchSpeedKind) {
        viewModel.speed = speed
        dependencies.preferences.setSpeed(speed)
    }
}

// MARK: - Hearing the phone

private extension WatchPresenter {
    func listenToPhone() async {
        for await event in dependencies.link.events() {
            receive(event)
        }
    }

    func receive(_ event: WatchEvent) {
        switch event {
        case .status(let status):
            viewModel.hasHeardFromPhone = true
            viewModel.isPhoneOutOfReach = false
            viewModel.sessions = status.sessions
            viewModel.modelNames = status.modelNames
            viewModel.modelIDs = status.modelIDs
            phoneModelName = status.modelName
            viewModel.modelName = status.modelName
            viewModel.phoneVoiceName = status.voiceName
        case .heard(let turnID, let text) where isCurrent(turnID):
            viewModel.caption = text
        case .sentence(let turnID, let text) where isCurrent(turnID):
            turn?.sentences.yield(Spoken(text: text, audio: nil))
        case .clip(let turnID, let text, let audio, let isLast) where isCurrent(turnID):
            turn?.clip.append(audio)
            if isLast, let clip = turn?.clip {
                turn?.sentences.yield(Spoken(text: text, audio: clip))
                turn?.clip = Data()
            }
        case .finished(let turnID) where isCurrent(turnID):
            endTurn(failure: nil)
        case .failed(let turnID, let kind) where isCurrent(turnID):
            endTurn(failure: kind)
        case .heard, .sentence, .clip, .finished, .failed:
            // Word of a turn that has already been given up.
            break
        }
    }

    /// Whether the event belongs to the turn under way, which then has the phone's attention for a while longer.
    func isCurrent(_ turnID: UUID) -> Bool {
        guard turn?.id == turnID else {
            return false
        }
        renewPatience()
        return true
    }
}
