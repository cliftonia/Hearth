import HearthDomain
import SwiftUI

/// A small bar beside the model's name under a Mac's composer that shows how full the fullest of the cloud plan's
/// limits is: a short track, filled from its leading end to that share. It opens the usage sheet. Where the ring of
/// an iPhone's bar carries the number, this one is quiet and carries it as its value and its tip alone.
struct UsageBarButton: View {
    private static let fullPercent: CGFloat = 100

    /// How full the fullest limit is, from 0 to 100; `nil` until the service has answered.
    let percent: Int?
    let action: () -> Void

    var body: some View {
        let isNearlySpent = (percent ?? 0) >= CloudUsage.nearlySpentPercent
        let size = HearthSize.usagePill
        // Never narrower than a dot, so that a little use is still seen; nothing at all until an answer has come.
        let filled = percent.map { max(size.height, size.width * CGFloat($0) / Self.fullPercent) } ?? 0
        let value = percent.map { Strings.usageRingValue(number: $0) } ?? ""
        Button(action: action) {
            Capsule()
                .fill(HearthColor.line)
                .frame(width: size.width, height: size.height)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(isNearlySpent ? HearthColor.danger : HearthColor.pine)
                        .frame(width: filled, height: size.height)
                }
                .frame(minHeight: HearthSize.optionChip.height)
                .padding(.horizontal, HearthSpacing.s8)
                .contentShape(Capsule())
                .hoverHighlight(Capsule())
        }
        .buttonStyle(.plain)
        .animation(.snappy, value: percent)
        .help(value.isEmpty ? Strings.usageRingLabel : value)
        .accessibilityLabel(Strings.usageRingLabel)
        .accessibilityValue(value)
    }
}
