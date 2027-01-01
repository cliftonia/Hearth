import SwiftUI

/// Says, above the message a long chat is now sent from, that what came before it reaches the model as a summary.
struct SummaryNoticeLine: View {
    var body: some View {
        Text(Strings.earlierSummarised)
            .font(.hearth(.footnote))
            .foregroundStyle(HearthColor.mute)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, alignment: .center)
            .accessibilityLabel(Strings.earlierSummarisedLabel)
    }
}
