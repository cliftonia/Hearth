import Foundation
import HearthWatchLink

/// How fast replies are spoken.
enum WatchSpeedKind: String, CaseIterable, Identifiable, Sendable {
    case slow
    case normal
    case fast

    var id: String {
        rawValue
    }

    /// The pace, where 1 is the system's usual one.
    var rate: Double {
        switch self {
        case .slow:
            0.85
        case .normal:
            1
        case .fast:
            1.15
        }
    }
}

/// How the watch reaches the phone.
struct WatchLinkProvider: Sendable {
    let send: @Sendable (WatchRequest) async throws -> Void
    /// Everything the phone says. There is one stream, for one listener.
    let events: @Sendable () -> AsyncStream<WatchEvent>
}

/// How the watch hears the wearer.
struct WatchRecorderProvider: Sendable {
    let requestPermission: @MainActor @Sendable () async -> Bool
    /// The recording once the wearer has paused, or `nil` if nobody spoke; the closure is told how loud they are.
    let record: @MainActor @Sendable (@MainActor (Double) -> Void) async throws -> Data?
}

/// How the watch speaks.
struct WatchSpeakerProvider: Sendable {
    let voices: @MainActor @Sendable () -> [WatchVoice]
    /// Words, voice and pace in; returns when they have been spoken or stopped.
    let speak: @MainActor @Sendable (String, String, Double) async -> Void
    /// Sound from the phone and pace in; returns when it has been played or stopped, `false` if it cannot be played.
    let play: @MainActor @Sendable (Data, Double) async -> Bool
    let stop: @MainActor @Sendable () -> Void
}

/// What the wearer chose on the watch itself, kept between launches.
struct WatchPreferencesProvider: Sendable {
    let voiceID: @Sendable () -> String
    let setVoiceID: @Sendable (String) -> Void
    let speed: @Sendable () -> WatchSpeedKind
    let setSpeed: @Sendable (WatchSpeedKind) -> Void
}

extension WatchLinkProvider {
    static func live(service: WatchLinkService = WatchLinkService()) -> WatchLinkProvider {
        WatchLinkProvider(send: { try await service.send($0) }, events: { service.events })
    }
}

extension WatchRecorderProvider {
    @MainActor
    static func live() -> WatchRecorderProvider {
        let recorder = WatchRecorder()
        return WatchRecorderProvider(
            requestPermission: { await recorder.requestPermission() },
            record: { try await recorder.record(onLevel: $0) }
        )
    }
}

extension WatchSpeakerProvider {
    @MainActor
    static func live() -> WatchSpeakerProvider {
        let speaker = WatchSpeaker()
        return WatchSpeakerProvider(
            voices: { speaker.voices() },
            speak: { await speaker.speak($0, voiceID: $1, speed: $2) },
            play: { await speaker.play($0, speed: $1) },
            stop: { speaker.stop() }
        )
    }
}

extension WatchPreferencesProvider {
    static func live() -> WatchPreferencesProvider {
        let voiceKey = "watch.voiceID"
        let speedKey = "watch.speed"
        return WatchPreferencesProvider(
            voiceID: { UserDefaults.standard.string(forKey: voiceKey) ?? "" },
            setVoiceID: { UserDefaults.standard.set($0, forKey: voiceKey) },
            speed: { UserDefaults.standard.string(forKey: speedKey).flatMap(WatchSpeedKind.init) ?? .normal },
            setSpeed: { UserDefaults.standard.set($0.rawValue, forKey: speedKey) }
        )
    }
}
