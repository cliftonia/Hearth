import HearthDomain
import SwiftUI

/// The saved prompts that match what is typed after a slash, as a menu over the composer, or a line
/// saying there are none yet when a slash is typed with nothing saved. Each row has the
/// prompt's name and the first line of its text; choosing one writes the prompt out in the composer.
struct PromptMenu: View {
    let presenter: ChatPresenter

    var body: some View {
        DropdownPanel {
            // A short list is shown whole, and the menu is no taller than it; a longer one scrolls.
            FitOrScroll(maximumHeight: HearthSize.dropdownList) { rows }
        }
    }

    /// The menu's rows as one view, so that it is the whole column that is asked whether it fits, and not each row.
    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(presenter.promptMatches) { prompt in
                DropdownRow(title: prompt.name, detail: prompt.firstLine, systemImage: "text.quote") {
                    presenter.choosePromptAction(prompt)
                }
            }
            Text(Strings.promptsEmptyHint)
                .font(.hearth(.footnote))
                .foregroundStyle(HearthColor.mute)
                .padding(HearthSpacing.s12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .folded(!presenter.isPromptHintShown)
        }
    }
}
