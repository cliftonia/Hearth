import SwiftUI

/// Offers its one view no more than a given height and is itself only as tall as that view turns out, where a frame
/// with a greatest height would grow to all it is offered and leave the view standing in empty room.
struct HeightCap: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(capped(proposal)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }

    private func capped(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: proposal.width, height: min(proposal.height ?? height, height))
    }
}

/// Shows its content whole where there is room for it, and lets it scroll where there is not: what every menu of
/// rows does with a list that may outgrow the window.
///
/// The content should be one view, such as a column of rows, so that it is the whole column that is asked whether
/// it fits, and not each row.
struct FitOrScroll<Content: View>: View {
    /// The tallest the content is drawn before it scrolls; a shorter one is no taller than itself. `nil` for as
    /// tall as there is room.
    var maximumHeight: CGFloat?
    @ViewBuilder let content: Content

    var body: some View {
        if let maximumHeight {
            HeightCap(height: maximumHeight) { fitted }
        } else {
            fitted
        }
    }

    private var fitted: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
    }
}
