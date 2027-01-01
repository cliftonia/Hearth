import HearthDomain
import SwiftUI

/// The menus a Mac's chat can have open, one at a time.
enum ChatDropdownKind: Hashable {
    /// What the plus button offers.
    case attachments
    /// The models and the effort, from the model chip.
    case models
    /// The project a new chat is begun in.
    case projects
    /// The persona a new chat is given.
    case personas
    /// The saved prompts that match what is typed after a slash.
    case prompts
}

/// The model picker as a Mac shows it: a menu that drops from the model chip. The server's own models come first,
/// each with a line saying what it can do and a tick on the one chosen; then the effort, the cloud's models and each
/// cloud provider's, each a row that turns the menu to its own list.
struct ModelDropdown: View {
    private enum PageKind {
        case models
        case effort
        /// The models of one of the sources after the first.
        case more(ModelGroup.SourceKind)
    }

    let presenter: ChatPresenter

    @State private var page: PageKind = .models

    var body: some View {
        DropdownPanel {
            switch page {
            case .models:
                modelsPage
            case .effort:
                effortPage
            case .more(let source):
                heading(rowTitle(for: source))
                list(of: presenter.modelGroups.first { $0.source == source }?.models ?? [])
            }
        }
    }

    // MARK: Pages

    @ViewBuilder private var modelsPage: some View {
        if presenter.viewModel.isPictureMode {
            pictureModels
        } else {
            let groups = presenter.modelGroups
            // The first source that has models is the list itself; with nothing on the server, that is the cloud's.
            list(of: groups.first?.models ?? [])
            if ModelPickerEffort.isOffered(by: presenter) {
                DropdownDivider()
                DropdownRow(title: Strings.effort, value: effortTitle(presenter.effortChoice), mark: .opens) { page = .effort }
            }
            DropdownDivider()
                .folded(groups.count < 2)
            ForEach(groups.dropFirst()) { group in
                DropdownRow(title: rowTitle(for: group.source), mark: .opens) { page = .more(group.source) }
            }
        }
    }

    /// What the row that opens a source's models is called.
    private func rowTitle(for source: ModelGroup.SourceKind) -> String {
        source == .serverCloud ? Strings.cloudModelsRow : source.title(custom: presenter.customProviderName)
    }

    @ViewBuilder private var effortPage: some View {
        let chosen = presenter.effortChoice
        let choices = presenter.effortChoices + (presenter.isSearchAvailable ? [.research] : [])
        heading(Strings.effort)
        ForEach(choices, id: \.self) { option in
            DropdownRow(
                title: effortTitle(option),
                detail: option == .research ? Strings.researchDetail : "",
                mark: option == chosen ? .tick : .none
            ) {
                presenter.selectEffortAction(option)
                close()
            }
        }
    }

    /// The row at the head of a list reached from the first one, which leads back to it.
    @ViewBuilder
    private func heading(_ title: String) -> some View {
        DropdownRow(title: title, systemImage: "chevron.left") { page = .models }
        DropdownDivider()
    }

    // MARK: Lists

    /// A short list is shown whole, and the menu is no taller than it; a longer one scrolls.
    private func list(of models: [ChatModel]) -> some View {
        FitOrScroll(maximumHeight: HearthSize.dropdownList) { rows(for: models) }
    }

    private func rows(for models: [ChatModel]) -> some View {
        // Worked out once for the whole list: a name for each model that no other model listed has.
        let labels = presenter.modelLabels
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(models) { model in
                DropdownRow(
                    title: labels[model.id] ?? model.displayName,
                    detail: Self.detail(for: model),
                    mark: model == presenter.viewModel.selectedModel ? .tick : .none
                ) {
                    presenter.selectModelAction(model)
                    close()
                }
            }
            Text(Strings.noModel)
                .font(.hearth(.subheadline))
                .foregroundStyle(HearthColor.mute)
                .padding(.horizontal, HearthSpacing.s16)
                .padding(.vertical, HearthSpacing.s8)
                .folded(!models.isEmpty)
        }
    }

    private var pictureModels: some View {
        let models = presenter.viewModel.pictureModels
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(models, id: \.self) { model in
                DropdownRow(title: model.name, detail: model.blurb, mark: model == presenter.selectedPictureModel ? .tick : .none) {
                    presenter.selectPictureModelAction(model)
                    close()
                }
            }
            Text(Strings.pictureNoModelsYet)
                .font(.hearth(.subheadline))
                .foregroundStyle(HearthColor.mute)
                .padding(.horizontal, HearthSpacing.s16)
                .padding(.vertical, HearthSpacing.s8)
                .folded(!models.isEmpty)
        }
    }

    // MARK: Words

    private func effortTitle(_ choice: EffortChoiceKind) -> String {
        choice.title(canThink: presenter.viewModel.selectedModel?.canThink == true)
    }

    /// What a model can do beyond answering in words, short enough for one line of a menu.
    static func detail(for model: ChatModel) -> String {
        [
            model.canThink ? Strings.modelThinksShort : "",
            model.isKnownToSee ? Strings.modelSees : "",
            model.canUseTools ? Strings.modelSearchesShort : ""
        ]
        .filter { !$0.isEmpty }
        .joined(separator: " · ")
    }

    private func close() {
        presenter.viewModel.openDropdown = nil
    }
}
