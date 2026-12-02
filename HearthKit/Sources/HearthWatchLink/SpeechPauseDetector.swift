import Foundation

/// Decides, from how loud the microphone is moment by moment, when the wearer has finished speaking.
///
/// The watch has no speech recogniser of its own, so it cannot wait for a last word; it waits for a silence instead.
public struct SpeechPauseDetector: Sendable, Equatable {
    /// What to do with the recording after the latest reading.
    public enum Verdict: Sendable, Equatable {
        case keepListening
        /// Speech was heard and has stopped: send what was recorded.
        case finished
        /// Nobody spoke: throw the recording away.
        case nothingSaid
    }

    /// The loudness, in decibels below full scale, above which sound counts as a voice in a quiet room.
    public static let quietRoomThreshold: Double = -38
    /// How far above the room's own noise a voice must rise.
    public static let riseAboveRoom: Double = 10
    /// The most the threshold may be, so that a wearer already speaking as the recording starts is still heard.
    public static let loudRoomThreshold: Double = -20
    /// The start of the recording, in which the room's own noise is measured.
    public static let roomSeconds: Double = 0.3
    /// How long a silence must last before what was said is sent, as on the phone.
    public static let pauseSeconds: Double = 1.4
    /// How long to wait for a first word.
    public static let patienceSeconds: Double = 10
    /// The longest recording sent, which keeps it within what one message between watch and phone may carry.
    public static let longestSeconds: Double = 24

    private var roomLevel: Double?
    private var roomReadings: [Double] = []
    private var lastVoiceAt: Double?

    public init() {}

    /// Whether a voice has been heard yet.
    public var hasHeardVoice: Bool {
        lastVoiceAt != nil
    }

    /// Takes one reading of the microphone.
    ///
    /// - Parameters:
    ///   - decibels: The average power, from about -160 (silence) to 0 (as loud as can be recorded).
    ///   - seconds: How long the recording has run.
    public mutating func read(decibels: Double, at seconds: Double) -> Verdict {
        guard let roomLevel else {
            roomReadings.append(decibels)
            if seconds >= Self.roomSeconds {
                self.roomLevel = roomReadings.reduce(0, +) / Double(roomReadings.count)
            }
            return .keepListening
        }
        let threshold = min(Self.loudRoomThreshold, max(Self.quietRoomThreshold, roomLevel + Self.riseAboveRoom))
        if decibels > threshold {
            lastVoiceAt = seconds
        }
        guard let lastVoiceAt else {
            return seconds >= Self.patienceSeconds ? .nothingSaid : .keepListening
        }
        if seconds - lastVoiceAt >= Self.pauseSeconds || seconds >= Self.longestSeconds {
            return .finished
        }
        return .keepListening
    }

    /// A loudness in decibels as a share from 0 to 1, for drawing.
    public static func level(decibels: Double) -> Double {
        min(1, max(0, (decibels + 50) / 50))
    }
}
