import HearthDomain
import SwiftUI

/// The models to choose from, as the model picker lists them in its sheet and in a Mac's popover: the server's own,
/// then the cloud's, then each cloud provider's, or the picture models while pictures are being made. Choosing one closes whichever shows it.
struct ModelPickerModels: View {
    let presenter: ChatPresenter

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: HearthSpacing.s16) {
            if presenter.viewModel.isPictureMode {
                pictureModels
            } else {
                chatModels
            }
        }
    }

    // MARK: Chat models

    /// The models on the server, then those in the cloud, then those of each cloud provider.
    @ViewBuilder private var chatModels: some View {
        if presenter.models.isEmpty {
            Text(Strings.noModel)
                .font(.hearth(.subheadline))
                .foregroundStyle(HearthColor.mute)
                .frame(maxWidth: .infinity)
                .padding(.vertical, HearthSpacing.s24)
        }
        // Worked out once for the whole list: a name for each model that no other in the list has.
        let labels = presenter.modelLabels
        ForEach(presenter.modelGroups) { group in
            self.group(title: group.source.title(custom: presenter.customProviderName), models: group.models, labels: labels)
        }
    }

    private func group(title: String, models: [ChatModel], labels: [ChatModel.ID: String]) -> some View {
        VStack(alignment: .leading, spacing: HearthSpacing.s6) {
            SectionHeading(title: title)
                .padding(.horizontal, HearthSpacing.s4)
            VStack(spacing: 0) {
                ForEach(models) { model in
                    row(
                        title: labels[model.id] ?? model.displayName,
                        detail: Self.detail(for: model),
                        isSelected: model == presenter.viewModel.selectedModel,
                        action: { presenter.selectModelAction(model) }
                    )
                    Hairline(axis: .horizontal)
                        .padding(.leading, HearthSpacing.s16)
                        .opacity(model.id == models.last?.id ? 0 : 1)
                }
            }
            .cardSurface(radius: HearthRadius.bubble)
        }
    }

    /// What a model can do beyond answering in words, as a line under its name.
    private static func detail(for model: ChatModel) -> String {
        [
            model.canThink ? Strings.modelThinks : "",
            model.isKnownToSee ? Strings.modelSees : "",
            model.canUseTools ? Strings.modelSearches : ""
        ]
        .filter { !$0.isEmpty }
        .joined(separator: " · ")
    }

    // MARK: Picture models

    @ViewBuilder private var pictureModels: some View {
        let models = presenter.viewModel.pictureModels
        if models.isEmpty {
            Text(Strings.pictureNoModelsYet)
                .font(.hearth(.subheadline))
                .foregroundStyle(HearthColor.mute)
                .frame(maxWidth: .infinity)
                .padding(.vertical, HearthSpacing.s24)
        } else {
            VStack(spacing: 0) {
                ForEach(models, id: \.self) { model in
                    row(
                        title: model.name,
                        detail: model.blurb,
                        isSelected: model == presenter.selectedPictureModel,
                        action: { presenter.selectPictureModelAction(model) }
                    )
                    Hairline(axis: .horizontal)
                        .padding(.leading, HearthSpacing.s16)
                        .opacity(model == models.last ? 0 : 1)
                }
            }
            .cardSurface(radius: HearthRadius.bubble)
        }
    }

    // MARK: Rows

    /// One model: its name, what it is good for, and a tick if it is the one chosen. Choosing closes the picker.
    private func row(title: String, detail: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: {
            Haptics.play(.selection)
            action()
            dismiss()
        }, label: {
            HStack(spacing: HearthSpacing.s12) {
                VStack(alignment: .leading, spacing: HearthSpacing.s2) {
                    Text(title)
                        .font(.hearth(.body))
                        .foregroundStyle(HearthColor.ink)
                        .lineLimit(2)
                    Text(detail)
                        .font(.hearth(.footnote))
                        .foregroundStyle(HearthColor.mute)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 2)
                        .frame(height: detail.isEmpty ? 0 : nil)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "checkmark")
                    .font(.hearth(.body).weight(.semibold))
                    .foregroundStyle(HearthColor.pine)
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, HearthSpacing.s16)
            .padding(.vertical, HearthSpacing.s12)
            .contentShape(Rectangle())
        })
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The effort that goes into a reply, as the model picker offers it beneath its models.
struct ModelPickerEffort: View {
    let presenter: ChatPresenter

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Whether there is anything to choose: not while pictures are being made, and not for a model that does not
    /// think on a device with no search address.
    @MainActor
    static func isOffered(by presenter: ChatPresenter) -> Bool {
        !presenter.viewModel.isPictureMode && (presenter.effortChoices.count > 1 || presenter.isSearchAvailable)
    }

    /// The effort that goes into a reply: how hard the chosen model thinks before it, or deep research. A menu, since
    /// the choices are few, and one choice at a time: choosing deep research leaves no level ticked, and choosing a
    /// level switches research off. Deep research is the same switch as behind the plus button, so each follows the
    /// other; a report is still thought about at the level last chosen.
    var body: some View {
        let canThink = presenter.viewModel.selectedModel?.canThink == true
        let chosen = presenter.effortChoice
        let title = chosen.title(canThink: canThink)
        return Menu {
            ModelPickerEffortChoices(presenter: presenter)
        } label: {
            // At the accessibility sizes the choice goes beneath the word Effort, where it has the width to be read.
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: HearthSpacing.s4))
                : AnyLayout(HStackLayout(spacing: HearthSpacing.s8))
            layout {
                Text(Strings.effort)
                    .font(.hearth(.body))
                    .foregroundStyle(HearthColor.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: HearthSpacing.s8) {
                    Text(title)
                        .font(.hearth(.body))
                        .foregroundStyle(chosen == .research ? HearthColor.pine : HearthColor.mute)
                        .lineLimit(2)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.hearth(.footnote))
                        .iconGlyphSize()
                        .foregroundStyle(HearthColor.mute)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, HearthSpacing.s16)
            .padding(.vertical, HearthSpacing.s14)
            .cardSurface(radius: HearthRadius.bubble)
        }
        .accessibilityLabel(Strings.effort)
        .accessibilityValue(title)
        .haptic(.selection, trigger: chosen)
    }
}

/// The efforts there are to choose from, as the items of a menu, with a tick on the one chosen.
struct ModelPickerEffortChoices: View {
    let presenter: ChatPresenter

    var body: some View {
        let canThink = presenter.viewModel.selectedModel?.canThink == true
        let chosen = presenter.effortChoice
        let choices = presenter.effortChoices + (presenter.isSearchAvailable ? [.research] : [])
        ForEach(choices, id: \.self) { option in
            Button(action: { presenter.selectEffortAction(option) }, label: {
                // A symbol with no name is a fault in the system's symbol set, so an option not chosen has text alone.
                if let symbol = ModelPickerSheet.menuSymbol(isChosen: option == chosen) {
                    Label(option.title(canThink: canThink), systemImage: symbol)
                } else {
                    Text(option.title(canThink: canThink))
                }
                if option == .research {
                    Text(Strings.researchDetail)
                }
            })
        }
    }
}
