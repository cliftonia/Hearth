import HearthWatchLink
import Observation

/// Where a spoken conversation on the watch stands.
enum WatchVoiceStateKind: Hashable {
    /// The phone is being asked to open the conversation.
    case connecting
    case listening
    case thinking
    case speaking
    case muted
    /// Nothing can be heard or asked just now; the caption says why.
    case unavailable
}

/// The screens beyond the first.
enum WatchRouteKind: Hashable {
    case voice
}

/// Everything the watch's screens show.
@MainActor
@Observable
final class WatchViewModel {
    // MARK: First screen

    /// The screens stacked on the first one.
    var path: [WatchRouteKind] = []
    var isSettingsPresented = false
    var sessions: [WatchSession] = []
    /// Whether the phone has answered since the app opened.
    var hasHeardFromPhone = false
    /// Whether the phone failed to answer the last time it was asked.
    var isPhoneOutOfReach = false

    // MARK: Conversation

    var state: WatchVoiceStateKind = .connecting
    /// The words being spoken back, or the reason nothing can be heard.
    var caption = ""
    /// How loud the wearer's voice is, from 0 to 1.
    var level: Double = 0

    // MARK: Settings

    var modelNames: [String] = []
    var modelName = ""
    /// Each model's identifier, in the order of `modelNames`; empty when the phone sent none.
    var modelIDs: [String] = []
    /// The voice the phone speaks in and the watch plays; empty when the phone has no speech server.
    var phoneVoiceName = ""
    var voices: [WatchVoice] = []
    /// Empty for the voice the system would choose.
    var voiceID = ""
    var speed: WatchSpeedKind = .normal
}
