import Foundation

// The welcome tour: its controls, its row in the settings, and each page's heading and points. Where a point says
// where something is found differently on a Mac, or only suits a phone, it has a wording of its own.
// swiftlint:disable line_length
extension Strings {
    static let tourTitle = String(localized: "tour.title", defaultValue: "Welcome to Hearth", bundle: .module)
    static let tourSkip = String(localized: "tour.skip", defaultValue: "Skip", bundle: .module)
    static let tourBack = String(localized: "tour.back", defaultValue: "Back", bundle: .module)
    static let tourContinue = String(localized: "tour.continue", defaultValue: "Continue", bundle: .module)
    static let tourGetStarted = String(localized: "tour.getStarted", defaultValue: "Get started", bundle: .module)
    static let tourSettingsRow = String(localized: "tour.settingsRow", defaultValue: "Take the tour", bundle: .module)
    static let tourSettingsRowDetail = String(localized: "tour.settingsRowDetail", defaultValue: "A few pages on what Hearth can do", bundle: .module)

    static func tourPagePosition(number: Int, total: Int) -> String {
        String(localized: "tour.pagePosition", defaultValue: "Page \(number) of \(total)", bundle: .module)
    }

    static let tourServerHeading = String(localized: "tour.server.heading", defaultValue: "Your assistant, on your own server", bundle: .module)
    static let tourServerAddress = String(localized: "tour.server.address", defaultValue: "Hearth talks to the models on a server you choose. Add its address in Settings, under Servers.", bundle: .module)
    static let tourServerCloud = String(localized: "tour.server.cloud", defaultValue: "Your chats go to that server. With your own key, set under Cloud providers, a provider's models go straight to that provider instead.", bundle: .module)
    static let tourServerPrivate = String(localized: "tour.server.private", defaultValue: "For a chat that uses no memories and adds none, use the eye button at the top of a new chat.", bundle: .module)
    static let tourServerProjects = String(localized: "tour.server.projects", defaultValue: "Keep related chats together in a project. Make one from the + menu or the chat list.", bundle: .module)

    static let tourAskingHeading = String(localized: "tour.asking.heading", defaultValue: "Ask it your way", bundle: .module)
    static let tourAskingPrompts = String(localized: "tour.asking.prompts", defaultValue: "Keep prompts you use often in Settings, under Saved prompts. Type / in a chat to choose one.", bundle: .module)
    static let tourAskingBlanks = String(localized: "tour.asking.blanks", defaultValue: "Write a blank as {{topic}} in a saved prompt, and Hearth asks you to fill it in each time.", bundle: .module)
    static let tourAskingPersonas = String(localized: "tour.asking.personas", defaultValue: "Set up personas in Settings, under Personas. Choose one for a new chat from the + menu.", bundle: .module)
    static let tourAskingPersonasMac = String(localized: "tour.asking.personas.mac", defaultValue: "Set up personas in Settings, under Personas. Choose one for a new chat beneath the message box.", bundle: .module)
    static let tourAskingVoice = String(localized: "tour.asking.voice", defaultValue: "Use the waveform button to talk out loud, or hold the message box to dictate.", bundle: .module)
    static let tourAskingVoiceMac = String(localized: "tour.asking.voice.mac", defaultValue: "Use the waveform button to talk out loud, or the microphone to dictate.", bundle: .module)

    static let tourMemoryHeading = String(localized: "tour.memory.heading", defaultValue: "It remembers and learns", bundle: .module)
    static let tourMemoryFacts = String(localized: "tour.memory.facts", defaultValue: "Hearth remembers lasting facts about you and how you like things done. See its memories in Settings, under Memory.", bundle: .module)
    static let tourMemoryLearn = String(localized: "tour.memory.learn", defaultValue: "Choose Learn from this chat in a chat's … menu to keep what worked.", bundle: .module)
    static let tourMemoryTidy = String(localized: "tour.memory.tidy", defaultValue: "Tidy memories, in Settings under Memory, merges duplicates. Nothing changes until you approve it.", bundle: .module)
    static let tourMemorySummary = String(localized: "tour.memory.summary", defaultValue: "The early part of a long chat is summarised for the model by itself. Every message stays on screen.", bundle: .module)

    static let tourAnswersHeading = String(localized: "tour.answers.heading", defaultValue: "Compare and improve answers", bundle: .module)
    static let tourAnswersVersions = String(localized: "tour.answers.versions", defaultValue: "Edit a message or choose Try again under a reply, then step between the versions with the arrows.", bundle: .module)
    static let tourAnswersAnotherModel = String(localized: "tour.answers.anotherModel", defaultValue: "Choose Ask another model under a reply, then Compare versions to see the answers side by side.", bundle: .module)
    static let tourAnswersDetails = String(localized: "tour.answers.details", defaultValue: "The i button under a reply shows how fast it was written and how long it is.", bundle: .module)

    static let tourMoreHeading = String(localized: "tour.more.heading", defaultValue: "Search, pictures and tasks", bundle: .module)
    static let tourMoreSearch = String(localized: "tour.more.search", defaultValue: "With a search server set in Settings, the globe by the message box searches the web before a reply.", bundle: .module)
    static let tourMorePictures = String(localized: "tour.more.pictures", defaultValue: "With a picture server set in Settings, choose Make a picture from the + menu.", bundle: .module)
    static let tourMoreTasks = String(localized: "tour.more.tasks", defaultValue: "Choose Schedule a task from the + menu to have a question asked at set times. Tasks need sync.", bundle: .module)

    static let tourDevicesHeading = String(localized: "tour.devices.heading", defaultValue: "Bring your chats and keep them in step", bundle: .module)
    static let tourDevicesImport = String(localized: "tour.devices.import", defaultValue: "Import from ChatGPT, near the end of Settings, brings in the text of your earlier chats.", bundle: .module)
    static let tourDevicesSync = String(localized: "tour.devices.sync", defaultValue: "Sync, in Settings, keeps chats, projects and memories in step between your devices through your own Hearth Hub.", bundle: .module)
    static let tourDevicesWatch = String(localized: "tour.devices.watch", defaultValue: "The Apple Watch app talks through this iPhone, so keep the phone within reach.", bundle: .module)
    static let tourDevicesAgain = String(localized: "tour.devices.again", defaultValue: "To see these pages again, choose Take the tour in Settings.", bundle: .module)
}
// swiftlint:enable line_length
