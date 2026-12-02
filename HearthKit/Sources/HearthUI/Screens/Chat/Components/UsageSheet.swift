import HearthDomain
import SwiftUI

/// How much of the cloud plan is used: the session and weekly limits as bars, the plan's allowance and any credit
/// bought, and what was asked of the service over the last week.
struct UsageSheet: View {
    let presenter: ChatPresenter

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Read once as the sheet opens: a reset is told against the moment the sheet was opened.
    @State private var openedAt = Date()

    var body: some View {
        let store = presenter.cloudUsageStore
        let wording = UsageWording.device
        VStack(spacing: 0) {
            UsageSheetHeader(
                isLoading: store.isLoading,
                refreshAction: { Task { await presenter.refreshUsageAction(byUser: true) } },
                closeAction: { dismiss() }
            )
            ScrollView {
                VStack(alignment: .leading, spacing: HearthSpacing.s24) {
                    UsageStatusLine(status: wording.status(isLoading: store.isLoading, failure: store.failure, checkedAt: store.checkedAt))
                    limits(store.usage, wording: wording)
                    credits(store.usage?.purchasedUsd, wording: wording)
                    week(store.usage?.week, wording: wording)
                    Text(Strings.usageNote)
                        .font(.hearth(.footnote))
                        .foregroundStyle(HearthColor.mute)
                        .padding(.horizontal, HearthSpacing.s4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, HearthSpacing.s16)
                .padding(.bottom, HearthSpacing.s24)
            }
        }
        .background(HearthColor.paper.ignoresSafeArea())
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    /// The plan's limits, each on a card of its own; or a word that the service told of none.
    @ViewBuilder
    private func limits(_ usage: CloudUsage?, wording: UsageWording) -> some View {
        if let session = usage?.session {
            UsageCard {
                UsageMeter(
                    title: Strings.usageSession,
                    percent: session.usedPercent,
                    share: wording.percent(session.usedPercent),
                    detail: wording.reset(session.resetsAt, now: openedAt)?.words ?? ""
                )
            }
        }
        if let weekly = usage?.weekly {
            UsageCard(header: Strings.usageWeekly) {
                UsageMeter(
                    title: Strings.usageAllModels,
                    percent: weekly.usedPercent,
                    share: wording.percent(weekly.usedPercent),
                    detail: wording.reset(weekly.resetsAt, now: openedAt)?.words ?? ""
                )
            }
        }
        if let allowance = usage?.allowance {
            let left = Strings.usageAllowanceLeft(left: wording.money(allowance.remainingUsd), whole: wording.money(allowance.totalUsd))
            let reset = wording.reset(allowance.resetsAt, now: openedAt)?.words ?? ""
            UsageCard(header: Strings.usageAllowance) {
                UsageMeter(
                    title: Strings.usageIncluded,
                    percent: allowance.usedPercent,
                    share: wording.percent(allowance.usedPercent),
                    detail: [left, reset].filter { !$0.isEmpty }.joined(separator: " · ")
                )
            }
        }
        if let usage, usage.mostUsedPercent == nil {
            Text(Strings.usageNoLimits)
                .font(.hearth(.subheadline))
                .foregroundStyle(HearthColor.mute)
                .padding(.horizontal, HearthSpacing.s4)
        }
    }

    /// Credit bought on top of the plan, where the service told of any.
    @ViewBuilder
    private func credits(_ purchasedUsd: Double?, wording: UsageWording) -> some View {
        if let purchasedUsd {
            UsageCard(header: Strings.usageCredits) {
                UsageValueRow(title: Strings.usageBalance, value: wording.money(purchasedUsd))
            }
        }
    }

    /// What was asked of the service over the last seven days.
    @ViewBuilder
    private func week(_ week: CloudUsage.Week?, wording: UsageWording) -> some View {
        if let week {
            UsageCard(header: Strings.usageWeek) {
                UsageValueRow(title: Strings.usageRequests, value: wording.count(week.requestCount))
                Hairline()
                    .padding(.leading, HearthSpacing.s16)
                UsageValueRow(title: Strings.usageTokens, value: wording.count(week.tokenCount))
                if let cost = week.costUsd {
                    Hairline()
                        .padding(.leading, HearthSpacing.s16)
                    UsageValueRow(title: Strings.usageCost, value: wording.money(cost))
                }
            }
        }
    }
}

/// The way out, the sheet's name, and asking again.
private struct UsageSheetHeader: View {
    let isLoading: Bool
    let refreshAction: () -> Void
    let closeAction: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: HearthSpacing.s8) {
            UsageHeaderButton(systemImage: "xmark", label: Strings.close, action: closeAction)
                .keyboardShortcut(.cancelAction)
            Text(Strings.usageTitle)
                .font(.hearth(.headline))
                .foregroundStyle(HearthColor.ink)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity)
            UsageHeaderButton(systemImage: "arrow.clockwise", label: Strings.usageRefresh) {
                Haptics.play(.light)
                refreshAction()
            }
            .disabled(isLoading)
            .opacity(isLoading ? Self.busyOpacity : 1)
        }
        .padding(.horizontal, HearthSpacing.s16)
        .padding(.top, HearthSpacing.s24)
        .padding(.bottom, HearthSpacing.s16)
    }

    /// How much of the refresh button shows while the service is being asked.
    private static let busyOpacity = 0.4
}

/// A round button at one end of the sheet's header, drawn as a sheet's close button is.
private struct UsageHeaderButton: View {
    private static let side: CGFloat = 36

    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.hearth(.footnote).weight(.semibold))
                .iconGlyphSize()
                .foregroundStyle(HearthColor.ink)
                .frame(width: Self.side, height: Self.side)
                .surface(Circle())
                .minimumHitTarget()
                .hoverHighlight(Circle())
        }
        .buttonStyle(.plain)
        .frame(width: HearthSize.minimumHitTarget)
        .accessibilityLabel(label)
        .largeContentLabel(label, systemImage: systemImage)
    }
}

/// That the service is being asked, why it could not be, or when it last answered. Announced as it changes.
private struct UsageStatusLine: View {
    let status: UsageStatusKind

    var body: some View {
        let hasFailed = if case .failed = status { true } else { false }
        Label(status.words, systemImage: hasFailed ? "exclamationmark.circle" : "checkmark.circle")
            .font(.hearth(.footnote))
            .foregroundStyle(hasFailed ? HearthColor.danger : HearthColor.mute)
            .padding(.horizontal, HearthSpacing.s4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(status.words)
            .onChange(of: status) { _, new in
                AccessibilityNotification.Announcement(new.words).post()
            }
    }
}

/// A card on the usage sheet, with a small heading above it where given.
private struct UsageCard<Content: View>: View {
    var header: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: HearthSpacing.s8) {
            Text(header ?? "")
                .font(.hearth(.subheadline).weight(.semibold))
                .foregroundStyle(HearthColor.ink)
                .padding(.horizontal, HearthSpacing.s4)
                .accessibilityAddTraits(.isHeader)
                .folded(header == nil)
            VStack(spacing: 0) {
                content
            }
            .cardSurface(radius: HearthRadius.bubble)
        }
    }
}

/// One limit: its name, how much of it is used, a bar filled that far, and when it is made whole.
private struct UsageMeter: View {
    private static let fullPercent: CGFloat = 100

    let title: String
    let percent: Int
    /// The share used, already written as a percentage: `70%`.
    let share: String
    /// What is left and when the limit is made whole; empty when neither is known.
    let detail: String

    var body: some View {
        let isNearlySpent = percent >= CloudUsage.nearlySpentPercent
        let used = Strings.usagePercentUsed(share: share)
        VStack(alignment: .leading, spacing: HearthSpacing.s10) {
            HStack(alignment: .firstTextBaseline, spacing: HearthSpacing.s8) {
                Text(title)
                    .font(.hearth(.body))
                    .foregroundStyle(HearthColor.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(used)
                    .font(.hearth(.subheadline))
                    .foregroundStyle(isNearlySpent ? HearthColor.danger : HearthColor.mute)
            }
            bar(isNearlySpent: isNearlySpent)
            Text(detail)
                .font(.hearth(.footnote))
                .foregroundStyle(HearthColor.mute)
                .folded(detail.isEmpty)
        }
        .padding(HearthSpacing.s16)
        // Heard as one thing: the limit's name, then how much is used and when it resets.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([used, detail].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    private func bar(isNearlySpent: Bool) -> some View {
        Capsule()
            .fill(HearthColor.bubble)
            .frame(height: HearthSize.usageBar)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    // Never narrower than it is tall, so that the least use still shows as a dot.
                    Capsule()
                        .fill(isNearlySpent ? HearthColor.danger : HearthColor.pine)
                        .frame(width: max(proxy.size.width * CGFloat(percent) / Self.fullPercent, HearthSize.usageBar))
                }
                .opacity(percent > 0 ? 1 : 0)
            }
            .animation(.snappy, value: percent)
    }
}

/// A name at one edge and what it comes to at the other.
private struct UsageValueRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: HearthSpacing.s8) {
            Text(title)
                .font(.hearth(.body))
                .foregroundStyle(HearthColor.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .font(.hearth(.body))
                .foregroundStyle(HearthColor.mute)
        }
        .padding(.horizontal, HearthSpacing.s16)
        .padding(.vertical, HearthSpacing.s12)
        .accessibilityElement(children: .combine)
    }
}
