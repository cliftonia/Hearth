import HearthDomain
import SwiftUI

/// The symbol personas are drawn with wherever one is named.
enum PersonaSymbol {
    static let name = "theatermasks"
}

/// What a menu in the row beneath a Mac's composer is opened by: a symbol, what is chosen, and a small chevron.
/// Drawn quietly while nothing is chosen.
struct OptionMenuLabel: View {
    let title: String
    let systemImage: String
    let isChosen: Bool

    var body: some View {
        HStack(spacing: HearthSpacing.s6) {
            Image(systemName: systemImage)
                .font(.hearth(.footnote))
                .foregroundStyle(isChosen ? HearthColor.pine : HearthColor.mute)
                .accessibilityHidden(true)
            Text(title)
                .font(.hearth(.footnote).weight(.medium))
                .foregroundStyle(isChosen ? HearthColor.ink : HearthColor.mute)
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
    }
}

/// The persona a new chat is to be given, or "No persona", and the menu that changes it: beside the project in the
/// row beneath a Mac's composer.
struct PersonaMenu: View {
    let presenter: ChatPresenter

    var body: some View {
        let chosen = presenter.chatPersona
        let title = chosen?.name ?? Strings.noPersona
        let viewModel = presenter.viewModel
        Button(action: { viewModel.toggleDropdown(.personas) }, label: {
            OptionMenuLabel(title: title, systemImage: PersonaSymbol.name, isChosen: chosen != nil)
        })
        .buttonStyle(.plain)
        .dropdown(isOpen: viewModel.openDropdown == .personas) {
            DropdownPanel {
                // With more personas than there is room for, the rows scroll.
                FitOrScroll { PersonaChoiceRows(presenter: presenter) }
            }
        }
        .accessibilityLabel(Strings.personaChooserLabel)
        .accessibilityValue(title)
    }
}

/// The personas there are to choose from as the rows of a menu, then "No persona", with a tick on the one the chat
/// uses. One view, so that it is the whole column that is asked whether it fits, and not each row.
struct PersonaChoiceRows: View {
    let presenter: ChatPresenter

    var body: some View {
        let chosen = presenter.chatPersona
        VStack(alignment: .leading, spacing: 0) {
            ForEach(presenter.personas) { persona in
                choice(persona.name, systemImage: PersonaSymbol.name, isChosen: presenter.isChosen(persona), id: persona.id)
            }
            DropdownDivider()
                .folded(presenter.personas.isEmpty)
            choice(Strings.noPersona, systemImage: "circle.slash", isChosen: chosen == nil, id: nil)
        }
    }

    /// One role the chat can be given, ticked when it is the one chosen.
    private func choice(_ title: String, systemImage: String, isChosen: Bool, id: Persona.ID?) -> some View {
        DropdownRow(title: title, systemImage: systemImage, mark: isChosen ? .tick : .none) {
            presenter.viewModel.openDropdown = nil
            presenter.choosePersonaAction(id)
        }
    }
}
