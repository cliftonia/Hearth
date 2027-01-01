import HearthDomain
import SwiftUI

// The tags above the chats: every tag in use under a heading that folds, and the row that says which tag's chats
// are listed.
extension SidebarView {
    /// The tags under their own heading, which folds as the projects' does and is left out while no chat carries a
    /// tag, and beneath them, while one tag's chats are listed, the row that says so and lets the tag go. While
    /// searching, only the tags whose names match are listed.
    @ViewBuilder var tagsSection: some View {
        let tags = presenter.tags
        let selected = presenter.selectedTag
        if !tags.isEmpty {
            foldingHeading(Strings.tags, kind: .tags, count: tags.count)
            if !isFolded(.tags) {
                ForEach(tags) { tag in
                    tagRow(tag, isSelected: tag.name == selected)
                }
            }
        }
        if let selected {
            tagFilterRow(selected)
        }
    }

    /// One tag and how many chats carry it. A tap lists those chats alone; a tap on the tag whose chats are listed
    /// lists every chat again.
    private func tagRow(_ tag: TagCount, isSelected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: HearthRadius.row, style: .continuous)
        return Button(action: { presenter.selectTagAction(tag.name) }, label: {
            HStack(spacing: HearthSpacing.s8) {
                Image(systemName: "tag")
                    .font(.hearth(.footnote))
                    .foregroundStyle(HearthColor.mute)
                    .frame(width: rowSymbolWidth)
                    .accessibilityHidden(true)
                Text(tag.name)
                    .font(HearthFont.listRow)
                    .foregroundStyle(HearthColor.ink)
                    .lineLimit(titleLineLimit)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(tag.count, format: .number)
                    .font(.hearth(.footnote))
                    .foregroundStyle(HearthColor.mute)
            }
            .padding(.horizontal, HearthSpacing.s10)
            .padding(.vertical, Self.rowVerticalPadding)
            .background(isSelected ? HearthColor.bubble : .clear, in: shape)
            .contentShape(Rectangle())
            .hoverHighlight(shape)
        })
        .buttonStyle(.plain)
        .padding(.horizontal, HearthSpacing.s8)
        .accessibilityLabel(tag.name)
        .accessibilityValue(Strings.tagChatCount(tag.count))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The tag whose chats alone are listed, beside the button that lists every chat again. It heads the chats, so
    /// it shows whether or not the tags above it are folded away.
    private func tagFilterRow(_ tag: String) -> some View {
        HStack(spacing: HearthSpacing.s8) {
            Image(systemName: "tag.fill")
                .font(.hearth(.subheadline))
                .foregroundStyle(HearthColor.pine)
                .accessibilityHidden(true)
            Text(Strings.tagFilter(name: tag))
                .font(.hearth(.headline))
                .foregroundStyle(HearthColor.ink)
                .lineLimit(titleLineLimit + 1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            IconButton(systemImage: "xmark", label: Strings.tagClearFilter, action: presenter.clearTagAction)
        }
        .padding(.leading, HearthSpacing.s18)
        .padding(.trailing, HearthSpacing.s8)
        .padding(.top, HearthSpacing.s8)
    }
}
