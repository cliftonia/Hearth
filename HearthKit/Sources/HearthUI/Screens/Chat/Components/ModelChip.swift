import HearthDomain
import SwiftUI

/// The model the message goes to and the effort chosen for it, or the picture model while pictures are being made.
/// Tapping it opens the picker where both are chosen: a sheet on an iPhone or iPad, and on a Mac a popover that
/// hangs from the chip itself.
///
/// Only one stands on the screen at a time, as each presents the same picker.
struct ModelChip: View {
    /// Rounds the chip into a capsule while it is one line high.
    private static let radius = HearthSize.optionChip.height / 2
    /// How strongly the effort is drawn beside the model's name.
    private static let effortOpacity = 0.78

    let presenter: ChatPresenter

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let viewModel = presenter.viewModel
        let name = viewModel.isPictureMode
            ? presenter.selectedPictureModel?.name ?? Strings.pictures
            : viewModel.selectedModel.map { presenter.modelLabels[$0.id] ?? $0.displayName } ?? Strings.noModel
        let effort = viewModel.isPictureMode ? "" : presenter.effortChipTitle
        // At the accessibility sizes the chip has a row to itself, and the name and the effort a line each.
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let chip = layoutChip(name: name, effort: effort, isLarge: isLarge)
        #if targetEnvironment(macCatalyst)
        // On a Mac the choices drop from the chip as a menu, as they do from the plus button beside it.
        Button(action: { viewModel.toggleDropdown(.models) }, label: { chip })
            .buttonStyle(.plain)
            .dropdown(isOpen: viewModel.openDropdown == .models, isTrailing: true) {
                ModelDropdown(presenter: presenter)
            }
        .accessibilityLabel(viewModel.isPictureMode ? Strings.pictureModelPickerLabel : Strings.modelPickerLabel)
        .accessibilityValue(effort.isEmpty ? name : Strings.modelAndEffort(model: name, effort: effort))
        #else
        Button(action: { viewModel.isModelPickerPresented = true }, label: { chip })
            .buttonStyle(.plain)
            .accessibilityLabel(viewModel.isPictureMode ? Strings.pictureModelPickerLabel : Strings.modelPickerLabel)
            .accessibilityValue(effort.isEmpty ? name : Strings.modelAndEffort(model: name, effort: effort))
        #endif
    }

    /// The model's name and the effort, drawn as the chip.
    private func layoutChip(name: String, effort: String, isLarge: Bool) -> some View {
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: HearthSpacing.s6))
        return layout {
            Text(name)
                .font(.hearth(.footnote).weight(.semibold))
                .foregroundStyle(HearthColor.ink)
                .lineLimit(1)
                .truncationMode(.middle)
            // The effort is quieter than the name, except research, which is drawn as strongly, so it is plain
            // that the next message will be researched.
            Text(effort)
                .font(.hearth(.footnote).weight(presenter.isResearchChosen ? .semibold : .regular))
                .foregroundStyle(HearthColor.mute)
                .opacity(presenter.isResearchChosen ? 1 : Self.effortOpacity)
                .lineLimit(1)
                // Research is never shortened; where room is tight the model's name gives way to it.
                .fixedSize(horizontal: presenter.isResearchChosen && !isLarge, vertical: false)
                .layoutPriority(1)
                .frame(width: effort.isEmpty && !isLarge ? 0 : nil)
                .folded(effort.isEmpty && isLarge)
        }
        .padding(.horizontal, HearthSpacing.s12)
        .padding(.vertical, isLarge ? HearthSpacing.s6 : 0)
        .frame(minHeight: HearthSize.optionChip.height)
        // The quiet fill of the plus button beside it, so that it reads as a label that can be changed and leaves the
        // brand colour to the one button that sends. On a Mac it is plain words until the pointer is over it or its
        // menu is open.
        .background(isFilled ? HearthColor.glassControl : .clear, in: shape(isLarge: isLarge))
        .minimumHitTarget()
        .hoverHighlight(shape(isLarge: isLarge))
    }

    /// Whether the chip stands on a fill of its own: always on an iPhone or iPad, and on a Mac only while its menu
    /// is open.
    private var isFilled: Bool {
        !MacWindow.isUsed || presenter.viewModel.openDropdown == .models
    }

    /// A capsule while the chip is one line high, and a card's corners when it is two.
    private func shape(isLarge: Bool) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: isLarge ? HearthRadius.card : Self.radius, style: .continuous)
    }
}
