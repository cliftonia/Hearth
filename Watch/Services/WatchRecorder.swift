import AVFoundation
import HearthWatchLink

/// Why nothing could be recorded.
enum WatchRecorderError: Error {
    case cannotRecord
}

/// Records what the wearer says, and stops when they pause.
@MainActor
final class WatchRecorder {
    /// Small enough that the longest recording still fits in one message to the phone, and plenty for speech.
    private static let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: 16_000,
        AVNumberOfChannelsKey: 1,
        AVEncoderBitRateKey: 16_000
    ]
    /// How often the microphone's loudness is read.
    private static let readingInterval: Duration = .milliseconds(100)

    /// Whether the wearer allows the microphone, asking them the first time.
    func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    /// Records until the wearer has spoken and paused. Cancelling the task stops the recording.
    ///
    /// - Parameter onLevel: Told how loud the voice is, from 0 to 1, about ten times a second.
    /// - Returns: The recording, or `nil` if nobody spoke.
    func record(onLevel: @MainActor (Double) -> Void) async throws -> Data? {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default)
        try session.setActive(true)
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("said.m4a")
        let recorder = try AVAudioRecorder(url: fileURL, settings: Self.settings)
        recorder.isMeteringEnabled = true
        guard recorder.record() else {
            throw WatchRecorderError.cannotRecord
        }
        defer {
            recorder.stop()
            try? FileManager.default.removeItem(at: fileURL)
            onLevel(0)
        }
        var detector = SpeechPauseDetector()
        let clock = ContinuousClock()
        let start = clock.now
        while true {
            try await Task.sleep(for: Self.readingInterval)
            recorder.updateMeters()
            let decibels = Double(recorder.averagePower(forChannel: 0))
            onLevel(SpeechPauseDetector.level(decibels: decibels))
            switch detector.read(decibels: decibels, at: (clock.now - start) / .seconds(1)) {
            case .keepListening:
                continue
            case .nothingSaid:
                return nil
            case .finished:
                recorder.stop()
                return try Data(contentsOf: fileURL)
            }
        }
    }
}
