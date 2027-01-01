@testable import HearthUI
import Testing

/// Which sections of the chat list are folded, and how that is stored between launches.
struct SidebarFoldsTests {
    @Test func `nothing is folded at first`() {
        let folds = SidebarFolds(storedValue: "")

        #expect(SidebarFoldKind.allCases.allSatisfy { !folds.isFolded($0) })
        #expect(folds.storedValue.isEmpty)
    }

    @Test func `toggling folds a section and toggling again opens it`() {
        var folds = SidebarFolds(storedValue: "")

        folds.toggle(.projects)
        #expect(folds.isFolded(.projects))
        #expect(!folds.isFolded(.pinned))

        folds.toggle(.projects)
        #expect(!folds.isFolded(.projects))
    }

    @Test func `folds survive being stored and read back in a fixed order`() {
        var folds = SidebarFolds(storedValue: "")
        folds.toggle(.projects)
        folds.toggle(.pinned)

        #expect(folds.storedValue == "pinned,projects")
        #expect(SidebarFolds(storedValue: folds.storedValue) == folds)
    }

    @Test func `unknown words in the stored text are passed over`() {
        let folds = SidebarFolds(storedValue: "scheduledTasks,somethingNew,,")

        #expect(folds.kinds == [.scheduledTasks])
    }

    @Test func `only the pinned and scheduled task groups fold`() {
        #expect(SidebarGroupKind.pinned.foldKind == .pinned)
        #expect(SidebarGroupKind.scheduledTasks.foldKind == .scheduledTasks)
        #expect([SidebarGroupKind.today, .yesterday, .previousWeek, .earlier].allSatisfy { $0.foldKind == nil })
    }

    // MARK: Searching

    @Test @MainActor func `a folded section is open once a search has answered, and spaces alone are not a search`() {
        let subject = SidebarViewModel()
        var folds = SidebarFolds(storedValue: "")
        folds.toggle(.pinned)

        #expect(subject.isFolded(.pinned, in: folds))

        subject.query = "   "
        #expect(!subject.isSearching)
        #expect(subject.isFolded(.pinned, in: folds))

        subject.query = "tomatoes"
        #expect(subject.isSearching)
        #expect(subject.isFolded(.pinned, in: folds))

        subject.searchResults = []
        #expect(!subject.isFolded(.pinned, in: folds))
    }

    @Test @MainActor func `the search button opens the field, and closing it forgets what was searched for`() {
        let subject = SidebarViewModel()

        subject.toggleSearch()
        #expect(subject.isSearchShowing)

        subject.query = "tomatoes"
        subject.toggleSearch()
        #expect(!subject.isSearchShowing)
        #expect(subject.query.isEmpty)
    }

    @Test @MainActor func `a field left holding words is closed, not opened, by its button`() {
        let subject = SidebarViewModel()
        subject.query = "tomatoes"

        subject.toggleSearch()

        #expect(!subject.isSearchOpen)
        #expect(subject.query.isEmpty)
    }
}
