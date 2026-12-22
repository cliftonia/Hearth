import HearthDomain
import SwiftUI

/// The sheet opened from the composer's model chip: the server's models to choose from, and the effort that goes
/// into a reply: how hard the chosen model thinks, or deep research. While pictures are being made it lists the
/// picture models instead.
///
/// What it lists is drawn by `ModelPickerModels` and `ModelPickerEffort`, which a Mac's `ModelPickerPopover` shows too.
struct ModelPickerSheet: View {
    let presenter: ChatPresenter

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isPictureMode = presenter.viewModel.isPictureMode
        VStack(spacing: 0) {
            SheetHeader(title: isPictureMode ? Strings.pictureModelSheetTitle : Strings.modelSheetTitle) { dismiss() }
            ScrollView {
                ModelPickerModels(presenter: presenter)
                    .padding(.horizontal, HearthSpacing.s16)
                    .padding(.bottom, HearthSpacing.s16)
            }
            // The effort stays in view below the list, however many models the server has.
            if ModelPickerEffort.isOffered(by: presenter) {
                ModelPickerEffort(presenter: presenter)
                    .padding(.horizontal, HearthSpacing.s16)
                    .padding(.top, HearthSpacing.s8)
                    .padding(.bottom, HearthSpacing.s16)
            }
        }
        .background(HearthColor.paper.ignoresSafeArea())
        // At the accessibility sizes half the screen holds barely a model, so the sheet opens at its full height.
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    /// The mark beside an option in the effort menu: a tick for the chosen one, and nothing for the rest.
    nonisolated static func menuSymbol(isChosen: Bool) -> String? {
        isChosen ? "checkmark" : nil
    }
}
