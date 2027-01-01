import UIKit

/// The themes of the welcome tour, one page each, in the order they are shown.
enum TourPageKind: Hashable, CaseIterable {
    /// The user's own server and models, private chats and projects.
    case server
    /// Saved prompts, personas and voice.
    case asking
    /// Memory, learning from a chat, tidying, and the summary of a long chat.
    case memory
    /// Versions of a message, another model's answer, and a reply's speed and size.
    case answers
    /// Web search, pictures and scheduled tasks.
    case more
    /// Importing chats, sync and the watch.
    case devices
}

/// The device the tour is read on, where that changes what a page says.
enum TourPlatformKind: Hashable, CaseIterable {
    case phone
    case pad
    case mac

    /// The device the app is running on.
    @MainActor static var current: TourPlatformKind {
        if MacWindow.isUsed {
            return .mac
        }
        return UIDevice.current.userInterfaceIdiom == .phone ? .phone : .pad
    }
}

/// One page of the welcome tour: a symbol, a short heading, and a few points that each say where a thing is found.
struct TourPageViewConfiguration: Hashable, Identifiable {
    let id: TourPageKind
    /// The SF Symbol drawn above the heading.
    let systemImage: String
    let heading: String
    let points: [String]
}

/// The pages of the welcome tour. All of the tour's wording is chosen here, from `Strings+Tour`, so that it is
/// changed in one place.
enum TourPages {
    /// The pages as they read on the given device.
    static func all(for platform: TourPlatformKind) -> [TourPageViewConfiguration] {
        TourPageKind.allCases.map { page($0, for: platform) }
    }

    private static func page(_ kind: TourPageKind, for platform: TourPlatformKind) -> TourPageViewConfiguration {
        TourPageViewConfiguration(id: kind, systemImage: systemImage(for: kind), heading: heading(for: kind), points: points(for: kind, on: platform))
    }

    private static func systemImage(for kind: TourPageKind) -> String {
        switch kind {
        case .server: "server.rack"
        case .asking: "text.bubble"
        case .memory: "lightbulb"
        case .answers: "rectangle.split.2x1"
        case .more: "globe"
        case .devices: "arrow.triangle.2.circlepath"
        }
    }

    private static func heading(for kind: TourPageKind) -> String {
        switch kind {
        case .server: Strings.tourServerHeading
        case .asking: Strings.tourAskingHeading
        case .memory: Strings.tourMemoryHeading
        case .answers: Strings.tourAnswersHeading
        case .more: Strings.tourMoreHeading
        case .devices: Strings.tourDevicesHeading
        }
    }

    private static func points(for kind: TourPageKind, on platform: TourPlatformKind) -> [String] {
        let isMac = platform == .mac
        switch kind {
        case .server:
            return [Strings.tourServerAddress, Strings.tourServerCloud, Strings.tourServerPrivate, Strings.tourServerProjects]
        case .asking:
            // A Mac chooses the persona beneath its message box, and has no holding to talk.
            return [
                Strings.tourAskingPrompts,
                Strings.tourAskingBlanks,
                isMac ? Strings.tourAskingPersonasMac : Strings.tourAskingPersonas,
                isMac ? Strings.tourAskingVoiceMac : Strings.tourAskingVoice
            ]
        case .memory:
            return [Strings.tourMemoryFacts, Strings.tourMemoryLearn, Strings.tourMemoryTidy, Strings.tourMemorySummary]
        case .answers:
            return [Strings.tourAnswersVersions, Strings.tourAnswersAnotherModel, Strings.tourAnswersDetails]
        case .more:
            return [Strings.tourMoreSearch, Strings.tourMorePictures, Strings.tourMoreTasks]
        case .devices:
            // The watch talks through the phone, so only a phone speaks of it.
            return [Strings.tourDevicesImport, Strings.tourDevicesSync]
                + (platform == .phone ? [Strings.tourDevicesWatch] : [])
                + [Strings.tourDevicesAgain]
        }
    }
}
