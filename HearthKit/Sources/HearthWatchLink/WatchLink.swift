import Foundation

/// A conversation the watch can pick up again.
public struct WatchSession: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let updatedAt: Date

    public init(id: String, title: String, updatedAt: Date) {
        self.id = id
        self.title = title
        self.updatedAt = updatedAt
    }
}

/// What the watch needs for its first screen and its settings: the latest conversations, and who may answer.
public struct WatchStatus: Codable, Sendable, Equatable {
    public var sessions: [WatchSession]
    public var modelNames: [String]
    public var modelName: String
    /// The voice the phone speaks replies in, which the watch then plays; empty when the phone has no speech
    /// server, and the watch speaks in a voice of its own.
    public var voiceName: String

    public init(sessions: [WatchSession] = [], modelNames: [String] = [], modelName: String = "", voiceName: String = "") {
        self.sessions = sessions
        self.modelNames = modelNames
        self.modelName = modelName
        self.voiceName = voiceName
    }
}

/// What the watch asks of the phone. The phone holds the conversations and the way to the servers; the watch holds
/// the microphone and the speaker.
public enum WatchRequest: Codable, Sendable, Equatable {
    /// Asks for the conversations and the models, answered with `WatchEvent.status`.
    case status
    /// Begins a conversation of its own for what is said next.
    case startSession
    /// Carries on the conversation with this identifier.
    case resumeSession(id: String)
    /// Something the wearer said, as recorded sound.
    case say(turnID: UUID, audio: Data)
    /// Gives up the reply that is on its way.
    case stop
    case chooseModel(name: String)
}

/// Why the phone could not do what was asked.
public enum WatchFailureKind: String, Codable, Sendable {
    /// The recording held no words.
    case nothingHeard
    /// The phone may not, or cannot, turn speech into text.
    case cannotListen
    /// The model did not answer.
    case cannotAnswer
    /// The conversation asked for is no longer on the phone.
    case sessionMissing
}

/// What the phone tells the watch.
public enum WatchEvent: Codable, Sendable, Equatable {
    case status(WatchStatus)
    /// The words the phone made of a recording.
    case heard(turnID: UUID, text: String)
    /// The next sentence of the reply, for the watch to speak in a voice of its own.
    case sentence(turnID: UUID, text: String)
    /// The next sentence of the reply as the phone's speech server spoke it, or one part of that sound: a sentence
    /// too long for one message comes in several, in order, the last of them marked.
    case clip(turnID: UUID, text: String, audio: Data, isLast: Bool)
    /// The reply is complete.
    case finished(turnID: UUID)
    case failed(turnID: UUID, kind: WatchFailureKind)
}

/// Turns requests and events into the bytes that pass between watch and phone, and back.
///
/// A property list is used because it carries recorded sound as it is, where JSON would swell it by a third.
public enum WatchLinkCodec {
    /// The most sound one message carries, which keeps it well within what the system lets a message hold.
    public static let clipPartSize = 40_000

    /// A spoken sentence as the events that carry it: one, or several if its sound is long.
    public static func clips(turnID: UUID, text: String, audio: Data) -> [WatchEvent] {
        let starts = Array(stride(from: audio.startIndex, to: audio.endIndex, by: clipPartSize))
        return starts.map { start in
            let end = min(start + clipPartSize, audio.endIndex)
            return .clip(turnID: turnID, text: text, audio: audio.subdata(in: start..<end), isLast: end == audio.endIndex)
        }
    }

    public static func encode(_ value: some Encodable) throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(value)
    }

    public static func decode<Value: Decodable>(_ kind: Value.Type, from data: Data) throws -> Value {
        try PropertyListDecoder().decode(kind, from: data)
    }
}
