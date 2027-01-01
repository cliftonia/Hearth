import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// When the welcome tour is shown, how it is stepped through and left, and what its pages hold.
@MainActor
struct TourPresenterTests {
    /// A device as the app opens on it, with a record of what the tour told the coordinator.
    @MainActor
    final class Fixture {
        var hasSeenTour = false
        var launch = TourLaunchKind.automatic
        var hasConversations = false
        /// Whether the app is unlocked with nothing over the chat.
        var isChatClear = true
        private(set) var savedCount = 0
        private(set) var presentationCount = 0
        private(set) var finishCount = 0
        private(set) lazy var store = TourStore(load: { self.hasSeenTour }, save: { _ in self.savedCount += 1 })

        func makeTestSubject() -> TourPresenter {
            let subject = TourPresenter(dependencies: TourPresenter.Dependencies(
                store: store,
                launch: launch,
                pages: TourPages.all(for: .phone),
                hasConversations: { self.hasConversations },
                isChatClear: { self.isChatClear }
            ))
            subject.delegate = self
            return subject
        }
    }

    @Test func `a new install is shown the tour once the chats are read, and it is not yet noted as seen`() {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()

        subject.storesLoadedAction()
        subject.storesLoadedAction()
        subject.presentIfOwedAction()

        #expect(fixture.presentationCount == 1)
        #expect(!fixture.store.hasSeenTour)
    }

    @Test func `with chats already saved nothing is shown, and the tour is noted as seen`() {
        let fixture = Fixture()
        fixture.hasConversations = true
        let subject = fixture.makeTestSubject()

        subject.storesLoadedAction()

        #expect(fixture.presentationCount == 0)
        #expect(fixture.store.hasSeenTour)
    }

    @Test func `a tour already seen stays away, unless the launch argument asks for it`() {
        let seen = Fixture()
        seen.hasSeenTour = true
        seen.makeTestSubject().storesLoadedAction()
        #expect(seen.presentationCount == 0)

        let forced = Fixture()
        forced.hasSeenTour = true
        forced.hasConversations = true
        forced.launch = .forced
        forced.makeTestSubject().storesLoadedAction()
        #expect(forced.presentationCount == 1)
    }

    @Test func `under the screenshot stand-ins nothing is shown and nothing is noted`() {
        let fixture = Fixture()
        fixture.launch = .suppressed
        let subject = fixture.makeTestSubject()

        subject.storesLoadedAction()

        #expect(fixture.presentationCount == 0)
        #expect(fixture.savedCount == 0)
    }

    @Test func `while the app is locked or a sheet is up the tour waits, and shows once the way is clear`() {
        let fixture = Fixture()
        fixture.isChatClear = false
        let subject = fixture.makeTestSubject()

        subject.storesLoadedAction()
        #expect(fixture.presentationCount == 0)

        fixture.isChatClear = true
        subject.presentIfOwedAction()
        subject.presentIfOwedAction()
        #expect(fixture.presentationCount == 1)
    }

    @Test func `Continue steps to the last page and then finishes, Back steps the other way, and finishing notes the tour as seen`() {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        let lastIndex = subject.viewModel.pages.count - 1

        subject.backAction()
        #expect(subject.viewModel.pageIndex == 0)
        subject.continueAction()
        subject.continueAction()
        subject.backAction()
        #expect(subject.viewModel.pageIndex == 1)
        #expect(fixture.finishCount == 0)

        for _ in 1..<lastIndex {
            subject.continueAction()
        }
        #expect(subject.viewModel.isLastPage)
        #expect(!fixture.store.hasSeenTour)

        subject.continueAction()
        #expect(subject.viewModel.pageIndex == lastIndex)
        #expect(fixture.finishCount == 1)
        #expect(fixture.store.hasSeenTour)
    }

    @Test func `Skip closes the tour and notes it as seen, and so does swiping the sheet away`() {
        let skipped = Fixture()
        skipped.makeTestSubject().finishAction()
        #expect(skipped.finishCount == 1)
        #expect(skipped.store.hasSeenTour)

        let swiped = Fixture()
        swiped.makeTestSubject().sheetDidDismissAction()
        #expect(swiped.store.hasSeenTour)
        #expect(swiped.savedCount == 1)
    }

    @Test func `opened again from the settings, the tour starts at its first page`() {
        let fixture = Fixture()
        fixture.hasSeenTour = true
        let subject = fixture.makeTestSubject()
        subject.continueAction()

        subject.begin()

        #expect(subject.viewModel.pageIndex == 0)
    }

    @Test(arguments: TourPlatformKind.allCases)
    func `every page has a symbol, a heading and two to four points, on five or six pages`(platform: TourPlatformKind) {
        let pages = TourPages.all(for: platform)

        #expect((5...6).contains(pages.count))
        #expect(Set(pages.map(\.id)).count == pages.count)
        for page in pages {
            #expect(!page.systemImage.isEmpty)
            #expect(!page.heading.isEmpty)
            #expect((2...4).contains(page.points.count))
            #expect(page.points.allSatisfy { !$0.isEmpty && !$0.contains("!") })
            #expect(Set(page.points).count == page.points.count)
        }
    }

    @Test func `only a phone is told of the watch, and a Mac of the row beneath its message box`() {
        let points: (TourPlatformKind) -> [String] = { platform in TourPages.all(for: platform).flatMap(\.points) }

        #expect(points(.phone).contains(Strings.tourDevicesWatch))
        #expect(!points(.pad).contains(Strings.tourDevicesWatch))
        #expect(!points(.mac).contains(Strings.tourDevicesWatch))
        #expect(points(.mac).contains(Strings.tourAskingPersonasMac))
        #expect(points(.pad).contains(Strings.tourAskingPersonas))
    }
}

extension TourPresenterTests.Fixture: TourPresenterDelegate {
    func tourPresenterDidRequestPresentation(_ presenter: TourPresenter) {
        presentationCount += 1
    }

    func tourPresenterDidFinish(_ presenter: TourPresenter) {
        finishCount += 1
    }
}
