import Observation

/// The welcome tour's own state: its pages and the one being read.
@MainActor
@Observable
final class TourViewModel {
    /// The pages, in order.
    let pages: [TourPageViewConfiguration]
    /// The place of the page being read, counting from zero. The pager is bound to it, so a swipe lands here.
    var pageIndex = 0

    init(pages: [TourPageViewConfiguration]) {
        self.pages = pages
    }

    var isFirstPage: Bool { pageIndex <= 0 }
    var isLastPage: Bool { pageIndex >= pages.count - 1 }
}
