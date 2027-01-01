import HearthDomain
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

    // MARK: What was found

    /// The chats a search found, best first, under one heading in place of the dated groups.
    @ViewBuilder
    func searchResults(_ results: [SidebarSearchResultViewConfiguration], hasProjectMarks: Bool) -> some View {
        heading(Strings.searchResults)
            .folded(results.isEmpty)
        ForEach(results) { result in
            // Keyed by everything it shows, so a row is drawn afresh when another message of its chat is found.
            conversationRow(result.row, hasProjectMark: result.row.isInProject && hasProjectMarks, match: result.match)
                .id(result)
        }
    }

    /// The chats found by what they mean, beneath those found by their words, under a heading of their own. Nothing
    /// of it shows while there are none.
    @ViewBuilder
    func relatedResults(_ results: [SidebarSearchResultViewConfiguration], hasProjectMarks: Bool) -> some View {
        heading(Strings.searchRelated)
            .folded(results.isEmpty)
        ForEach(results) { result in
            conversationRow(result.row, hasProjectMark: result.row.isInProject && hasProjectMarks, match: result.match)
                .id(result)
        }
    }

    /// The line beneath a chat that was found: who wrote the message, and the part of it around the words searched
    /// for, which stand out.
    func snippetLine(_ match: SidebarSearchMatchViewConfiguration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: HearthSpacing.s4) {
            Text(match.speaker)
                .font(.hearth(.caption, weight: .semibold))
                .foregroundStyle(HearthColor.mute)
                .fixedSize()
            Text(Self.emphasised(match))
                .font(.hearth(.caption))
                .foregroundStyle(HearthColor.mute)
                .lineLimit(titleLineLimit)
        }
    }

    /// The line of a message with the words searched for darker and heavier than the rest. A place that is not in
    /// the line is passed over.
    private static func emphasised(_ match: SidebarSearchMatchViewConfiguration) -> AttributedString {
        var line = AttributedString(match.snippet)
        let length = line.characters.count
        for range in match.emphasis where range.lowerBound >= 0 && range.upperBound <= length {
            let start = line.index(line.startIndex, offsetByCharacters: range.lowerBound)
            let end = line.index(start, offsetByCharacters: range.count)
            line[start..<end].swiftUI.foregroundColor = HearthColor.ink
            line[start..<end].swiftUI.font = .hearth(.caption, weight: .semibold)
        }
        return line
    }
}
