import Foundation

/// The watch app's words.
enum WatchStrings {
    static let appName = String(localized: "watch.appName", defaultValue: "Hearth")
    static let newSession = String(localized: "watch.newSession", defaultValue: "New session")
    static let recents = String(localized: "watch.recents", defaultValue: "Recents")
    static let noRecents = String(localized: "watch.noRecents", defaultValue: "Your conversations will appear here.")
    static let phoneOutOfReach = String(localized: "watch.phoneOutOfReach", defaultValue: "Keep your iPhone nearby and unlocked once after it restarts.")
    static let waitingForPhone = String(localized: "watch.waitingForPhone", defaultValue: "Looking for your iPhone…")
    static let settings = String(localized: "watch.settings", defaultValue: "Settings")
    static let close = String(localized: "watch.close", defaultValue: "Close")

    static let stateConnecting = String(localized: "watch.state.connecting", defaultValue: "Connecting…")
    static let stateListening = String(localized: "watch.state.listening", defaultValue: "Listening")
    static let stateThinking = String(localized: "watch.state.thinking", defaultValue: "Thinking…")
    static let stateSpeaking = String(localized: "watch.state.speaking", defaultValue: "Speaking")
    static let stateMuted = String(localized: "watch.state.muted", defaultValue: "Muted")
    static let stateUnavailable = String(localized: "watch.state.unavailable", defaultValue: "Paused")

    static let mute = String(localized: "watch.mute", defaultValue: "Mute")
    static let unmute = String(localized: "watch.unmute", defaultValue: "Unmute")
    static let tryAgain = String(localized: "watch.tryAgain", defaultValue: "Try again")
    static let endSession = String(localized: "watch.endSession", defaultValue: "End session")
    static let interrupt = String(localized: "watch.interrupt", defaultValue: "Stop the reply")

    static let microphoneDenied = String(localized: "watch.microphoneDenied", defaultValue: "Allow the microphone for Hearth in the Watch app's settings.")
    static let cannotRecord = String(localized: "watch.cannotRecord", defaultValue: "The microphone is busy.")
    static let cannotReachPhone = String(localized: "watch.cannotReachPhone", defaultValue: "Your iPhone is out of reach.")
    static let cannotListen = String(localized: "watch.cannotListen", defaultValue: "Open Hearth on your iPhone and allow speech recognition.")
    static let cannotAnswer = String(localized: "watch.cannotAnswer", defaultValue: "No answer came back.")
    static let sessionMissing = String(localized: "watch.sessionMissing", defaultValue: "That conversation is gone.")

    static let model = String(localized: "watch.model", defaultValue: "Model")
    static let voice = String(localized: "watch.voice", defaultValue: "Voice")
    static let voiceDefault = String(localized: "watch.voice.default", defaultValue: "Default")
    static let voiceFromPhone = String(localized: "watch.voice.fromPhone", defaultValue: "The voice chosen in Hearth on your iPhone. Change it there.")
    static let speed = String(localized: "watch.speed", defaultValue: "Speed")
    static let speedSlow = String(localized: "watch.speed.slow", defaultValue: "Slow")
    static let speedNormal = String(localized: "watch.speed.normal", defaultValue: "Normal")
    static let speedFast = String(localized: "watch.speed.fast", defaultValue: "Fast")
    static let settingsFootnote = String(localized: "watch.settings.footnote", defaultValue: "Your conversations and servers stay on your iPhone.")
}
