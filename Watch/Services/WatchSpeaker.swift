import AVFoundation

/// A voice the watch can speak in.
struct WatchVoice: Identifiable, Hashable, Sendable {
    /// Empty for the voice the system would choose.
    let id: String
    let name: String
}

/// Speaks replies aloud in one of the watch's own voices.
@MainActor
final class WatchSpeaker: NSObject {
    private let synthesizer = AVSpeechSynthesizer()
    /// The clip from the phone being played, and who waits for it to end.
    private var playing: (player: AVAudioPlayer, finished: CheckedContinuation<Void, Never>)?
    /// What is being spoken, and who waits for it to end.
    private var current: (utterance: ObjectIdentifier, finished: CheckedContinuation<Void, Never>)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// The voices for the watch's language, by name.
    func voices() -> [WatchVoice] {
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(language) }
            .map { WatchVoice(id: $0.identifier, name: $0.name) }
            .sorted { $0.name < $1.name }
    }

    /// Returns when the words have been spoken or `stop` was called.
    ///
    /// - Parameter speed: The pace, where 1 is the system's usual one.
    func speak(_ text: String, voiceID: String, speed: Double) async {
        stop()
        let utterance = AVSpeechUtterance(string: text)
        if let voice = AVSpeechSynthesisVoice(identifier: voiceID) {
            utterance.voice = voice
        }
        let rate = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
        utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, rate))
        await withCheckedContinuation { continuation in
            current = (ObjectIdentifier(utterance), continuation)
            synthesizer.speak(utterance)
        }
    }

    /// Plays a sentence the phone's speech server spoke. Returns when it has been played or `stop` was called.
    ///
    /// - Parameter speed: The pace, where 1 is as it was recorded.
    /// - Returns: `false` if the sound cannot be played, and the words should be spoken instead.
    func play(_ audio: Data, speed: Double) async -> Bool {
        stop()
        guard let player = try? AVAudioPlayer(data: audio) else {
            return false
        }
        player.delegate = self
        player.enableRate = true
        player.rate = Float(speed)
        guard player.play() else {
            return false
        }
        await withCheckedContinuation { finished in
            playing = (player, finished)
        }
        return true
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        current?.finished.resume()
        current = nil
        playing?.player.stop()
        playing?.finished.resume()
        playing = nil
    }

    /// Lets go of whoever waits for this clip; one that was stopped has nobody waiting any more.
    private func clipEnded(_ player: ObjectIdentifier) {
        guard let playing, ObjectIdentifier(playing.player) == player else {
            return
        }
        playing.finished.resume()
        self.playing = nil
    }

    /// Lets go of whoever waits for this utterance; one that was stopped has nobody waiting any more.
    private func ended(_ utterance: ObjectIdentifier) {
        guard current?.utterance == utterance else {
            return
        }
        current?.finished.resume()
        current = nil
    }
}

extension WatchSpeaker: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let identifier = ObjectIdentifier(utterance)
        Task { @MainActor in self.ended(identifier) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let identifier = ObjectIdentifier(utterance)
        Task { @MainActor in self.ended(identifier) }
    }
}

extension WatchSpeaker: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let identifier = ObjectIdentifier(player)
        Task { @MainActor in self.clipEnded(identifier) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        let identifier = ObjectIdentifier(player)
        Task { @MainActor in self.clipEnded(identifier) }
    }
}
