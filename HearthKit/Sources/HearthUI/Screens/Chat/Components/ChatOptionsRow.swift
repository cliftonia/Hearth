import HearthDomain
import SwiftUI

/// The row beneath a Mac's composer, as wide as it. At its trailing end stand the model that will answer and,
/// while a cloud model is chosen and a key for asking is saved, the small bar that shows how much of the cloud plan is
/// used. Under a new chat its leading end holds the project the chat is to be begun in; a chat that has begun is
/// moved from its own menu, and a line stands there saying that what is answered may be wrong.
struct ChatOptionsRow: View {
    let presenter: ChatPresenter

    var body: some View {
        HStack(spacing: HearthSpacing.s8) {
            ZStack(alignment: .leading) {
                projectMenu
                    .opacity(presenter.isNewChat ? 1 : 0)
                    .allowsHitTesting(presenter.isNewChat)
                    .accessibilityHidden(!presenter.isNewChat)
                Text(Strings.mistakesWarning)
                    .font(.hearth(.caption))
                    .foregroundStyle(HearthColor.mute)
                    .lineLimit(1)
                    .opacity(presenter.isNewChat ? 0 : 1)
                    .accessibilityHidden(presenter.isNewChat)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ModelChip(presenter: presenter)
            if presenter.showsCloudUsage {
                UsageBarButton(percent: presenter.cloudUsageStore.usage?.mostUsedPercent) {
                    Task { await presenter.usageAction() }
                }
            }
        }
        // Just inside the card's own edges, so the words at either end stand under the card's controls.
        .padding(.horizontal, HearthSpacing.s16)
        // Clear of the composer above and of the window's edge beneath.
        .padding(.top, HearthSpacing.s8)
        .padding(.bottom, HearthSpacing.s12)
    }

    /// The project the chat is to be begun in, or "No project", and the menu that changes it or makes a new one.
    private var projectMenu: some View {
        let chosen = presenter.chatProject
        let title = chosen?.name ?? Strings.noProject
        let viewModel = presenter.viewModel
        return Button(action: { viewModel.openDropdown = viewModel.openDropdown == .projects ? nil : .projects }, label: {
            HStack(spacing: HearthSpacing.s6) {
                Image(systemName: chosen == nil ? "folder" : "folder.fill")
                    .font(.hearth(.footnote))
                    .foregroundStyle(chosen == nil ? HearthColor.mute : HearthColor.pine)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.hearth(.footnote).weight(.medium))
                    .foregroundStyle(chosen == nil ? HearthColor.mute : HearthColor.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.down")
                    .font(.hearth(.caption2).weight(.semibold))
                    .foregroundStyle(HearthColor.mute)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, HearthSpacing.s10)
            .frame(minHeight: HearthSize.optionChip.height)
            .contentShape(Capsule())
            .minimumHitTarget()
            .hoverHighlight(Capsule())
        })
        .buttonStyle(.plain)
        .dropdown(isOpen: viewModel.openDropdown == .projects) {
            DropdownPanel {
                // With more projects than there is room for, the rows scroll.
                ViewThatFits(in: .vertical) {
                    projectColumn
                    ScrollView { projectColumn }
                }
            }
        }
        .accessibilityLabel(Strings.projectChooserLabel)
        .accessibilityValue(title)
    }

    /// The menu's rows as one view, so that it is the whole column that is asked whether it fits, and not each row.
    private var projectColumn: some View {
        let chosen = presenter.chatProject
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(presenter.projectChoices) { project in
                choice(project.name, systemImage: "folder", isChosen: project.id == chosen?.id, projectID: project.id)
            }
            DropdownDivider()
                .folded(presenter.projectChoices.isEmpty)
            choice(Strings.noProject, systemImage: "tray", isChosen: chosen == nil, projectID: nil)
            DropdownRow(title: Strings.newProjectEllipsis, systemImage: "folder.badge.plus") {
                presenter.viewModel.openDropdown = nil
                presenter.newProjectAction()
            }
        }
    }

    /// One place the chat can be begun in, ticked when it is the one chosen.
    private func choice(_ title: String, systemImage: String, isChosen: Bool, projectID: Project.ID?) -> some View {
        DropdownRow(title: title, systemImage: systemImage, mark: isChosen ? .tick : .none) {
            presenter.viewModel.openDropdown = nil
            Task { await presenter.chooseProjectAction(projectID) }
        }
    }
}
