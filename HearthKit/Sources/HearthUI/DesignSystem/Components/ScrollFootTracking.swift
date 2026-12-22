import SwiftUI

extension View {
    /// Keeps `isAtFoot` true while a scroll view rests at, or close to, the end of what it holds, and false once the
    /// reader has scrolled away from it.
    ///
    /// A conversation follows a reply as it is written only while this is true, so that scrolling up to read is not
    /// fought with. Systems too old to say where a scroll view rests are taken to be at the foot.
    func tracksScrollFoot(_ isAtFoot: Binding<Bool>) -> some View {
        modifier(ScrollFootTracking(isAtFoot: isAtFoot))
    }
}

private struct ScrollFootTracking: ViewModifier {
    /// How far from the end still counts as resting at it: more than a reply grows by in one step, a table included.
    private static let reach: CGFloat = 240

    @Binding var isAtFoot: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18, macCatalyst 18, *) {
            content.onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.containerSize.height >= geometry.contentSize.height + geometry.contentInsets.bottom - Self.reach
            } action: { _, isNear in
                isAtFoot = isNear
            }
        } else {
            content
        }
    }
}
