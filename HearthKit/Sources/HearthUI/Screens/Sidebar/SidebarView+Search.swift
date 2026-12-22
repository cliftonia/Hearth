import SwiftUI

// Searching the chats: a round button beside the brand, like those at the top of a chat, and the field it opens beneath.
extension SidebarView {
    /// What stands above the list: the brand beside the search button, and the search field beneath them. On a Mac,
    /// the rows that begin a chat and search, with the field beneath those.
    @ViewBuilder
    func head(query: Binding<String>) -> some View {
        if MacWindow.isUsed {
            macNavigation(query: query)
        } else {
            brandRow
            searchField(text: query)
        }
    }

    /// The app's mark and name, and the button that opens the search field.
    private var brandRow: some View {
        HStack(spacing: HearthSpacing.s10) {
            HearthMark(sideLength: 26)
            Text(Strings.brand)
                .font(HearthFont.brand)
                .foregroundStyle(HearthColor.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            searchButton
        }
        .padding(.leading, HearthSpacing.s18)
        .padding(.trailing, HearthSpacing.s14)
        .padding(.top, HearthSpacing.s4)
        .padding(.bottom, HearthSpacing.s8)
    }

    /// Opens the search field and puts the cursor in it, or closes it and forgets what was searched for, as the
    /// search button and a Mac's search row both do.
    func toggleSearch() {
        let isShowing = presenter.viewModel.isSearchShowing
        withAnimation(reduceMotion ? nil : .snappy) {
            presenter.viewModel.toggleSearch()
        }
        isSearchFocused = !isShowing
    }

    /// Opens the search field and puts the cursor in it, or closes it and forgets what was searched for.
    private var searchButton: some View {
        let isShowing = presenter.viewModel.isSearchShowing
        return GlassCircleButton(
            systemImage: isShowing ? "xmark" : "magnifyingglass",
            label: isShowing ? Strings.closeSearch : Strings.searchChats,
            action: toggleSearch
        )
    }

    /// The search field, folded away until it is opened or holds words.
    func searchField(text: Binding<String>) -> some View {
        HStack(spacing: HearthSpacing.s8) {
            Image(systemName: "magnifyingglass")
                .font(.hearth(.footnote))
                .foregroundStyle(HearthColor.mute)
                .accessibilityHidden(true)
            TextField(Strings.searchChats, text: text)
                .font(.hearth(.body))
                .foregroundStyle(HearthColor.ink)
                .autocorrectionDisabled()
                .focused($isSearchFocused)
        }
        .padding(.horizontal, HearthSpacing.s12)
        .padding(.vertical, HearthSpacing.s10)
        .cardSurface()
        .padding(.horizontal, HearthSpacing.s14)
        .padding(.bottom, HearthSpacing.s4)
        .folded(!presenter.viewModel.isSearchShowing)
    }
}
