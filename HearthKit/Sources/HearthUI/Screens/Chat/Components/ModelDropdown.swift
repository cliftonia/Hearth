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
}

/// The model picker as a Mac shows it: a menu that drops from the model chip. The server's own models come first,
/// each with a line saying what it can do and a tick on the one chosen; then the effort and the cloud's models, each
/// a row that turns the menu to its own list.
struct ModelDropdown: View {
    private enum PageKind {
        case models
        case effort
        case more
    }

    /// The tallest a list of models grows before it scrolls.
    private static let listHeight: CGFloat = 320

    let presenter: ChatPresenter

    @State private var page: PageKind = .models

    var body: some View {
        DropdownPanel {
            switch page {
            case .models:
                modelsPage
            case .effort:
                effortPage
            case .more:
                heading(Strings.cloudModelsRow)
                list(of: presenter.models.filter(\.isCloud))
            }
        }
    }

    // MARK: Pages

    @ViewBuilder private var modelsPage: some View {
        if presenter.viewModel.isPictureMode {
            pictureModels
        } else {
            let local = presenter.models.filter { !$0.isCloud }
            let cloud = presenter.models.filter(\.isCloud)
            // With nothing on the server, the cloud's models are the list itself.
            list(of: local.isEmpty ? cloud : local)
            if ModelPickerEffort.isOffered(by: presenter) {
                DropdownDivider()
                DropdownRow(title: Strings.effort, value: effortTitle(presenter.effortChoice), mark: .opens) { page = .effort }
            }
            if !local.isEmpty, !cloud.isEmpty {
                DropdownDivider()
                DropdownRow(title: Strings.cloudModelsRow, mark: .opens) { page = .more }
            }
        }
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
        HeightCap(height: Self.listHeight) {
            ViewThatFits(in: .vertical) {
                rows(for: models)
                ScrollView { rows(for: models) }
            }
        }
    }

    private func rows(for models: [ChatModel]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(models) { model in
                DropdownRow(
                    title: model.displayName,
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
            model.canSee ? Strings.modelSees : "",
            model.canUseTools ? Strings.modelSearchesShort : ""
        ]
        .filter { !$0.isEmpty }
        .joined(separator: " · ")
    }

    private func close() {
        presenter.viewModel.openDropdown = nil
    }
}

/// Offers its one view no more than a given height and is itself only as tall as that view turns out, where a frame
/// with a greatest height would grow to all it is offered and leave the view standing in empty room.
private struct HeightCap: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(capped(proposal)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }

    private func capped(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: proposal.width, height: min(proposal.height ?? height, height))
    }
}
