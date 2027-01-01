import HearthDomain
import SwiftUI

/// Two versions of one reply set beside each other, to choose the answer the chat goes on from. On a wide window
/// they stand side by side, and on a narrow one the first is above the second. It opens on the version shown in the
/// chat and the one before it; where there are more than two, each side steps through them by itself.
struct CompareSheet: View {
    let presenter: ChatPresenter
    /// The reply whose versions are compared.
    let messageID: Message.ID

    @Environment(\.dismiss) private var dismiss
    /// The places of the two versions shown, counting from zero.
    @State private var leadingIndex: Int
    @State private var trailingIndex: Int
    /// The width the sheet has, which decides whether the versions stand side by side.
    @State private var width: CGFloat = 0

    init(presenter: ChatPresenter, messageID: Message.ID) {
        self.presenter = presenter
        self.messageID = messageID
        let message = presenter.comparedMessage(messageID)
        let pair = ReplyComparison.openingPair(versionIndex: message?.versionIndex ?? 0, count: message?.versionCount ?? 0)
        _leadingIndex = State(initialValue: pair?.leading ?? 0)
        _trailingIndex = State(initialValue: pair?.trailing ?? 0)
    }

    var body: some View {
        let versions = presenter.comparedMessage(messageID)?.allVersions ?? []
        let layout = width >= HearthSize.compareColumnsWidth
            ? AnyLayout(HStackLayout(alignment: .top, spacing: HearthSpacing.s12))
            : AnyLayout(VStackLayout(spacing: HearthSpacing.s12))
        VStack(spacing: 0) {
            SheetHeader(title: Strings.compareTitle) { dismiss() }
            layout {
                column(at: leadingIndex, in: versions) { leadingIndex = $0 }
                column(at: trailingIndex, in: versions) { trailingIndex = $0 }
            }
            .padding(.horizontal, HearthSpacing.s16)
            .padding(.bottom, HearthSpacing.s16)
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .background(HearthColor.paper.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .modifier(RoomyPresentation())
    }

    /// One side: the version at the given place, or nothing where the reply no longer has one there.
    @ViewBuilder
    private func column(at index: Int, in versions: [ReplyVersion], show: @escaping (Int) -> Void) -> some View {
        if versions.indices.contains(index) {
            CompareColumn(
                version: versions[index],
                index: index,
                count: versions.count,
                isShownInChat: index == presenter.comparedMessage(messageID)?.versionIndex,
                stepAction: { offset in show(ReplyComparison.stepped(from: index, by: offset, count: versions.count)) },
                useAction: { Task { await presenter.useComparedVersionAction(index) } }
            )
        }
    }
}

/// Gives the sheet a page's width where the system has one to give, so that two versions have room side by side.
private struct RoomyPresentation: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, macCatalyst 18.0, *) {
            content.presentationSizing(.page)
        } else {
            content
        }
    }
}

/// One version in the comparison: the model that wrote it as a heading with its speed and size beneath, the answer as a reply is set in the chat,
/// scrolling by itself, and the button that makes it the answer the chat goes on from.
private struct CompareColumn: View {
    let version: ReplyVersion
    /// The version's place among them all, counting from zero.
    let index: Int
    let count: Int
    /// Whether this is the version the chat shows at this moment.
    let isShownInChat: Bool
    /// Steps this side by the given number of versions: one for the next, minus one for the one before.
    let stepAction: (Int) -> Void
    let useAction: () -> Void

    @Environment(\.locale) private var locale

    var body: some View {
        let name = ReplyComparison.modelName(version.modelID) ?? Strings.compareVersion(number: index + 1)
        VStack(alignment: .leading, spacing: 0) {
            heading(name)
            Hairline(axis: .horizontal)
            ScrollView {
                MarkdownSection(markdown: version.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(HearthSpacing.s14)
            }
            .frame(maxHeight: .infinity)
            Hairline(axis: .horizontal)
            useButton(name)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .cardSurface(radius: HearthRadius.bubble)
        .clipShape(RoundedRectangle(cornerRadius: HearthRadius.bubble, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }

    /// The model's name, a note where this is the version the chat shows, and the arrows between the versions
    /// where there are more than the two on screen.
    private func heading(_ name: String) -> some View {
        HStack(spacing: HearthSpacing.s8) {
            VStack(alignment: .leading, spacing: HearthSpacing.s2) {
                Text(name)
                    .font(.hearth(.headline))
                    .foregroundStyle(HearthColor.ink)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                Text(Strings.compareShownInChat)
                    .font(.hearth(.footnote))
                    .foregroundStyle(HearthColor.mute)
                    .folded(!isShownInChat)
                // How fast and how long this answer was, so that the two can be judged against each other.
                ReplyStatisticsLine(parts: statistics)
                    .folded(statistics.isEmpty)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if count > 2 {
                VersionStepper(index: index, count: count, stepAction: stepAction)
            }
        }
        .padding(.horizontal, HearthSpacing.s14)
        .padding(.vertical, HearthSpacing.s8)
    }

    /// The version's speed and size, as far as the server said.
    private var statistics: ReplyStatisticsFormatter.Parts {
        ReplyStatisticsFormatter(locale: locale).parts(for: version.statistics)
    }

    private func useButton(_ name: String) -> some View {
        Button(action: {
            Haptics.play(.selection)
            useAction()
        }, label: {
            Text(Strings.useThisAnswer)
                .font(.hearth(.subheadline).weight(.semibold))
                .foregroundStyle(HearthColor.onPine)
                .multilineTextAlignment(.center)
                .padding(.horizontal, HearthSpacing.s18)
                .padding(.vertical, HearthSpacing.s10)
                .frame(maxWidth: .infinity, minHeight: HearthSize.minimumHitTarget)
                .background(HearthColor.pine, in: Capsule())
                .hoverHighlight(Capsule())
        })
        .buttonStyle(.plain)
        .padding(HearthSpacing.s12)
        .accessibilityLabel(Strings.useAnswer(from: name))
    }
}
