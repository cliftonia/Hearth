import SwiftUI

extension View {
    /// Fills a shape behind the view and draws a hairline border just inside its edge.
    ///
    /// Every bordered surface in the app is drawn through this, so that fills and borders stay in step.
    func surface<S: InsettableShape>(_ shape: S, fill: Color = HearthColor.card, border: Color = HearthColor.line) -> some View {
        background(fill, in: shape)
            .overlay { shape.strokeBorder(border, lineWidth: HearthSize.hairline) }
    }

    /// A raised, rounded rectangle: the composer, a code block, a table, the search field.
    func cardSurface(radius: CGFloat = HearthRadius.card, border: Color = HearthColor.line) -> some View {
        surface(RoundedRectangle(cornerRadius: radius, style: .continuous), border: border)
    }

    /// A see-through surface for something that floats over scrolling content, which shows softened through it.
    ///
    /// A frosted fill under a wash of the card's colour, with one hairline of the same weight all the way round. The
    /// system's glass is not used for it: glass draws a bright rim of its own, heavier along its upper and lower
    /// edges, which beside the hairline read as two outlines of uneven weight.
    func frostedSurface<S: InsettableShape>(_ shape: S) -> some View {
        background(HearthColor.glassWash, in: shape)
            .background(.ultraThinMaterial, in: shape)
            .overlay { shape.strokeBorder(HearthColor.glassEdge, lineWidth: HearthSize.hairline) }
    }

    /// A pill: an attached file, the caption of a voice conversation.
    func capsuleSurface(fill: Color = HearthColor.card) -> some View {
        surface(Capsule(), fill: fill)
    }

    /// A softly filled capsule for a quiet control on a see-through surface, where an outline alone is lost against
    /// whatever shows through.
    func glassControlSurface(_ border: Color? = nil) -> some View {
        background(HearthColor.glassControl, in: Capsule())
            .overlay { Capsule().strokeBorder(border ?? .clear, lineWidth: HearthSize.hairline) }
    }

    /// A capsule's outline with nothing behind it, for a quiet control.
    func capsuleOutline(_ color: Color = HearthColor.line) -> some View {
        overlay { Capsule().strokeBorder(color, lineWidth: HearthSize.hairline) }
    }
}
