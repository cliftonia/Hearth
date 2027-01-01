import SwiftUI

/// Dictates into the composer's field; it turns to the danger colour while the microphone is live.
struct ComposerDictationButton: View {
    let presenter: ChatPresenter

    var body: some View {
        let isDictating = presenter.viewModel.isDictating
        return Button(action: { Task { await presenter.dictationAction() } }, label: {
            Image(systemName: isDictating ? "mic.fill" : "mic")
                .font(.hearth(.subheadline).weight(.medium))
                .iconGlyphSize()
                .foregroundStyle(isDictating ? HearthColor.danger : HearthColor.ink)
                .frame(size: HearthSize.composerControl)
                .glassControlSurface(isDictating ? HearthColor.danger : nil)
                .minimumHitTarget()
                .hoverHighlight(Capsule())
        })
        .buttonStyle(.plain)
        .accessibilityLabel(isDictating ? Strings.stopDictation : Strings.dictate)
        .largeContentLabel(isDictating ? Strings.stopDictation : Strings.dictate, systemImage: "mic")
    }
}
