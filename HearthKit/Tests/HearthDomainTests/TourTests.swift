import Foundation
@testable import HearthDomain
import Testing

/// Whether the welcome tour is owed as the app opens, and how the note that it was seen is kept.
@MainActor
struct TourTests {
    @Test func `a new install, with no note and no chats, is shown the tour`() {
        #expect(TourRules().decision(launch: .automatic, hasSeenTour: false, hasConversations: false) == .show)
    }

    @Test func `someone with chats already is not interrupted, and the tour is noted as seen for them`() {
        #expect(TourRules().decision(launch: .automatic, hasSeenTour: false, hasConversations: true) == .markSeen)
    }

    @Test(arguments: [true, false])
    func `once seen, the tour does not show by itself again`(hasConversations: Bool) {
        #expect(TourRules().decision(launch: .automatic, hasSeenTour: true, hasConversations: hasConversations) == .leave)
    }

    @Test(arguments: [true, false], [true, false])
    func `the launch argument shows the tour whatever is saved, or keeps it away and notes nothing`(hasSeenTour: Bool, hasConversations: Bool) {
        let rules = TourRules()

        #expect(rules.decision(launch: .forced, hasSeenTour: hasSeenTour, hasConversations: hasConversations) == .show)
        #expect(rules.decision(launch: .suppressed, hasSeenTour: hasSeenTour, hasConversations: hasConversations) == .leave)
    }

    @Test func `the screenshot stand-ins keep the tour away unless the argument asks for it`() {
        let rules = TourRules()

        #expect(rules.launch(showTourArgument: nil, usesStandIns: false) == .automatic)
        #expect(rules.launch(showTourArgument: nil, usesStandIns: true) == .suppressed)
        #expect(rules.launch(showTourArgument: true, usesStandIns: true) == .forced)
        #expect(rules.launch(showTourArgument: false, usesStandIns: false) == .suppressed)
    }

    @Test func `the note that the tour was seen is written once and found at the next launch`() throws {
        let defaults = try #require(UserDefaults(suiteName: "TourTests-\(UUID().uuidString)"))
        let subject = TourStore.live(userDefaults: defaults)
        #expect(!subject.hasSeenTour)

        subject.markSeen()

        #expect(subject.hasSeenTour)
        #expect(TourStore.live(userDefaults: defaults).hasSeenTour)
    }
}
