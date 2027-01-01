#if DEBUG
import Foundation
import HearthWatchLink

/// Stand-ins for the phone, the microphone and the speaker, so that the screens can be looked at in a simulator.
///
/// Chosen with the launch argument `-HearthWatchSample`, followed by `home`, `voice` or `settings`.
enum WatchSample {
    /// Which screen the launch arguments ask for, or `nil` when the app is to run for real.
    static var screen: String? {
        UserDefaults.standard.string(forKey: "HearthWatchSample")
    }

    static let status = WatchStatus(
        sessions: [
            WatchSession(id: "1", title: "Weekend hike plan", updatedAt: Date(timeIntervalSinceNow: -3_600)),
            WatchSession(id: "2", title: "Sourdough starter rescue", updatedAt: Date(timeIntervalSinceNow: -86_400)),
            WatchSession(id: "3", title: "Gift ideas for Sam", updatedAt: Date(timeIntervalSinceNow: -259_200))
        ],
        modelNames: ["Sample Large", "Sample Small"],
        modelName: "Sample Large"
    )

    @MainActor
    static func dependencies() -> WatchPresenter.Dependencies {
        let (events, continuation) = AsyncStream.makeStream(of: WatchEvent.self)
        let link = WatchLinkProvider(
            send: { request in
                switch request {
                case .status:
                    continuation.yield(.status(status))
                case .say(let turnID, _):
                    continuation.yield(.heard(turnID: turnID, text: "What should I pack?"))
                    continuation.yield(.sentence(turnID: turnID, text: "Water, a warm layer and a map."))
                    continuation.yield(.finished(turnID: turnID))
                case .startSession, .resumeSession, .stop, .chooseModel:
                    break
                }
            },
            events: { events }
        )
        let recorder = WatchRecorderProvider(
            requestPermission: { true },
            record: { onLevel in
                for step in 0..<40 {
                    try await Task.sleep(for: .milliseconds(100))
                    onLevel(step.isMultiple(of: 2) ? 0.7 : 0.3)
                }
                return Data()
            }
        )
        let speaker = WatchSpeakerProvider(
            voices: { [WatchVoice(id: "sample", name: "Sample Voice")] },
            speak: { _, _, _ in try? await Task.sleep(for: .seconds(3)) },
            play: { _, _ in true },
            stop: {}
        )
        let preferences = WatchPreferencesProvider(voiceID: { "" }, setVoiceID: { _ in }, speed: { .normal }, setSpeed: { _ in })
        return WatchPresenter.Dependencies(link: link, recorder: recorder, speaker: speaker, preferences: preferences, makeTurnID: { UUID() })
    }
}
#endif
