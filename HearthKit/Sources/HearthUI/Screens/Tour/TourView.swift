import SwiftUI

/// The welcome tour: a few pages on what the app can do, swiped or stepped through with Continue, with Skip always
/// at hand and Get started on the last page.
///
/// It is a sheet: nearly the whole screen on a phone, and a centred sheet on an iPad or a Mac, where the words keep
/// to a comfortable width. Each page scrolls, so that nothing is lost at a large text size.
struct TourView: View {
    /// The widest a page's words grow.
    private static let readingWidth: CGFloat = 480
    /// The side of the round patch a page's symbol stands on.
    private static let symbolSide: CGFloat = 72
    /// The dot before each point, and each dot of the page indicator.
    private static let dotSide: CGFloat = 7

    let presenter: TourPresenter

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var viewModel = presenter.viewModel
        VStack(spacing: 0) {
            topBar(isFirstPage: viewModel.isFirstPage)
            TabView(selection: $viewModel.pageIndex) {
                ForEach(Array(viewModel.pages.enumerated()), id: \.element.id) { index, page in
                    pageContent(page)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            footer(viewModel)
        }
        .background(HearthColor.paper.ignoresSafeArea())
        .tint(HearthColor.pine)
        .modifier(TourSheetSizing())
    }

    // MARK: Bars

    /// Back at the leading edge, from the second page on, the tour's name in the middle, and Skip at the trailing edge.
    private func topBar(isFirstPage: Bool) -> some View {
        HStack(alignment: .center, spacing: HearthSpacing.s8) {
            barButton(Strings.tourBack) { step(presenter.backAction) }
                .opacity(isFirstPage ? 0 : 1)
                .allowsHitTesting(!isFirstPage)
                .accessibilityHidden(isFirstPage)
            Text(Strings.tourTitle)
                .font(.hearth(.headline))
                .foregroundStyle(HearthColor.ink)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity)
            barButton(Strings.tourSkip, action: presenter.finishAction)
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, HearthSpacing.s16)
        .padding(.top, HearthSpacing.s24)
        .padding(.bottom, HearthSpacing.s8)
    }

    /// A quiet button of words in the top bar.
    private func barButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.hearth(.subheadline).weight(.medium))
                .foregroundStyle(HearthColor.pine)
                .padding(.horizontal, HearthSpacing.s8)
                .minimumHitTarget()
                .contentShape(Rectangle())
                .hoverHighlight(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    /// The page indicator, and the button that goes on: Continue, or Get started on the last page.
    private func footer(_ viewModel: TourViewModel) -> some View {
        let title = viewModel.isLastPage ? Strings.tourGetStarted : Strings.tourContinue
        return VStack(spacing: HearthSpacing.s16) {
            pageIndicator(index: viewModel.pageIndex, count: viewModel.pages.count)
            Button(action: { step(presenter.continueAction) }, label: {
                Text(title)
                    .font(.hearth(.body).weight(.semibold))
                    .foregroundStyle(HearthColor.onPine)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, HearthSpacing.s18)
                    .padding(.vertical, HearthSpacing.s14)
                    .background(HearthColor.pine, in: Capsule())
                    .contentShape(Capsule())
            })
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
            .accessibilityLabel(title)
            .frame(maxWidth: Self.readingWidth)
        }
        .padding(.horizontal, HearthSpacing.s24)
        .padding(.top, HearthSpacing.s12)
        .padding(.bottom, HearthSpacing.s24)
    }

    /// A dot for each page, the one being read in the brand colour. VoiceOver reads it as "Page 2 of 6" and steps
    /// through the pages with a swipe up or down.
    private func pageIndicator(index: Int, count: Int) -> some View {
        HStack(spacing: HearthSpacing.s8) {
            ForEach(0..<count, id: \.self) { place in
                Circle()
                    .fill(place == index ? HearthColor.pine : HearthColor.line)
                    .frame(width: Self.dotSide, height: Self.dotSide)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Strings.tourPagePosition(number: index + 1, total: count))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                // Stepping past the last page with VoiceOver does not close the tour; its button does.
                if !presenter.viewModel.isLastPage {
                    step(presenter.continueAction)
                }
            case .decrement:
                step(presenter.backAction)
            @unknown default:
                break
            }
        }
    }

    // MARK: Pages

    /// One page: its symbol on a patch of the brand's soft colour, its heading, and its points.
    private func pageContent(_ page: TourPageViewConfiguration) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HearthSpacing.s24) {
                VStack(spacing: HearthSpacing.s16) {
                    Image(systemName: page.systemImage)
                        .font(.hearth(.title2, weight: .medium))
                        .iconGlyphSize()
                        .foregroundStyle(HearthColor.pine)
                        .frame(width: Self.symbolSide, height: Self.symbolSide)
                        .background(HearthColor.pineSoft, in: Circle())
                        .accessibilityHidden(true)
                    Text(page.heading)
                        .font(HearthFont.display)
                        .foregroundStyle(HearthColor.ink)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: HearthSpacing.s16) {
                    ForEach(page.points, id: \.self, content: point)
                }
            }
            .padding(.horizontal, HearthSpacing.s24)
            .padding(.vertical, HearthSpacing.s24)
            .frame(maxWidth: Self.readingWidth)
            .frame(maxWidth: .infinity)
        }
    }

    /// One point of a page, behind a small dot.
    private func point(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: HearthSpacing.s12) {
            Circle()
                .fill(HearthColor.pine)
                .frame(width: Self.dotSide, height: Self.dotSide)
                // Lifted from the baseline to the middle of the first line's small letters.
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] + Self.dotSide / 2 }
                .accessibilityHidden(true)
            Text(text)
                .font(.hearth(.body))
                .foregroundStyle(HearthColor.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Turns the page, sliding unless the user has asked for less motion.
    private func step(_ action: () -> Void) {
        withAnimation(reduceMotion ? nil : .default, action)
    }
}

/// Gives the tour's sheet room for a whole page on a Mac and an iPad, where a sheet is otherwise only as large as
/// the system makes it: over a Mac's settings window that is too short for a page's four points. The pages have
/// no size of their own, as each scrolls, so the size asked for is said here; a window too small for it, or text
/// too large, still gets a sheet that fits, with the page scrolling. A phone's sheet is left as it is.
private struct TourSheetSizing: ViewModifier {
    /// The size at which the longest page shows whole at the default text size.
    private static let comfortableSize = CGSize(width: 520, height: 640)

    func body(content: Content) -> some View {
        if #available(iOS 18.0, macCatalyst 18.0, *), UIDevice.current.userInterfaceIdiom != .phone {
            content
                .frame(idealWidth: Self.comfortableSize.width, idealHeight: Self.comfortableSize.height)
                .presentationSizing(.fitted)
        } else {
            content
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }
}

/// Presents the welcome tour as a sheet, from the chat or from the settings.
struct TourPresentation: ViewModifier {
    @Binding var isPresented: Bool
    let coordinator: AppCoordinator

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented, onDismiss: coordinator.tourSheetDidDismiss) {
            TourView(presenter: coordinator.tourPresenter)
        }
    }
}
