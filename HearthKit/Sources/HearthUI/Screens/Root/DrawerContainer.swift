import HearthCore
import SwiftUI

/// A panel that slides in from the leading edge over dimmed content, by button or by drag. With Reduce Motion on it
/// appears and goes without sliding, except under the finger.
struct DrawerContainer<Drawer: View, Content: View>: View {
    /// The share of the screen's width the drawer covers, up to `HearthSize.drawerMaximumWidth`.
    private static var widthFraction: CGFloat { 0.84 }
    /// How dark the content behind a fully open drawer becomes. Dark content needs a deeper veil to fall back
    /// from a drawer of nearly the same colour.
    private static func scrimOpacity(for colorScheme: ColorScheme) -> Double {
        colorScheme == .dark ? 0.55 : 0.32
    }

    @Binding var isOpen: Bool
    @ViewBuilder let drawer: Drawer
    @ViewBuilder let content: Content

    @GestureState private var dragTranslationX: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let width = min(proxy.size.width * Self.widthFraction, HearthSize.drawerMaximumWidth)
            // How far open the drawer is, from 0 to 1, following the finger while it is dragged.
            let progress = (((isOpen ? width : 0) + dragTranslationX) / width).clamped(to: 0...1)
            ZStack(alignment: .leading) {
                content
                    .accessibilityHidden(isOpen)
                HearthColor.scrim
                    .opacity(Self.scrimOpacity(for: colorScheme) * progress)
                    .ignoresSafeArea()
                    .allowsHitTesting(isOpen)
                    .onTapGesture {
                        Haptics.play(.light)
                        isOpen = false
                    }
                    .accessibilityHidden(true)
                drawer
                    .frame(width: width)
                    // A hairline down its open edge keeps the drawer apart from the chat, above all in the dark.
                    .overlay(alignment: .trailing) {
                        Hairline(axis: .vertical)
                            .ignoresSafeArea()
                            .opacity(progress > 0 ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                    .offset(x: (progress - 1) * width)
                    .accessibilityHidden(!isOpen)
                    // While open, VoiceOver keeps to the drawer, and the two-finger scrub closes it.
                    .accessibilityAddTraits(isOpen ? .isModal : [])
                    .accessibilityAction(.escape) { isOpen = false }
            }
            .simultaneousGesture(dragGesture(width: width))
            .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: isOpen)
            .animation(.interactiveSpring, value: dragTranslationX)
            // The keyboard sits above every view, so left up it would cover the drawer as it opens.
            .onChange(of: isOpen) { _, isNowOpen in
                if isNowOpen {
                    Keyboard.dismiss()
                }
            }
        }
    }

    /// A sideways drag follows the finger; on release, a flick or a drag past a third of the way settles it.
    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 20)
            .updating($dragTranslationX) { value, state, _ in
                guard abs(value.translation.width) > abs(value.translation.height) else {
                    return
                }
                state = value.translation.width
            }
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else {
                    return
                }
                let travel = value.predictedEndTranslation.width
                if isOpen, travel < -width / 3 {
                    isOpen = false
                } else if !isOpen, travel > width / 3 {
                    isOpen = true
                }
            }
    }
}
