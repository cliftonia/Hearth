import SwiftUI

/// The shell of a settings page that keeps a list of the user's own: the saved prompts, the personas, the memories.
///
/// It draws the list between whatever sections the page puts above and below it, with a line in its place while it
/// is empty, and gives every row the same three ways to be deleted: a swipe, its menu (touch and hold, or a
/// secondary click on a Mac, and among its VoiceOver actions), and Edit.
struct SettingsListPage<Item: Identifiable, Header: View, Row: View, Trailer: View>: View {
    let title: String
    let items: [Item]
    /// What stands in the list's place while it holds nothing.
    let emptyText: String
    /// What is said beneath the list; `nil` for nothing.
    var listFooter: String?
    let deleteAction: (Item.ID) async -> Void
    /// The sections above the list.
    @ViewBuilder let header: Header
    @ViewBuilder let row: (Item) -> Row
    /// The sections below the list.
    @ViewBuilder let trailer: Trailer

    /// Whether the list is being edited. Kept here, rather than left to the navigation, so that editing can end by
    /// itself once the last row is gone and Edit can no longer be tapped.
    @State private var editMode: EditMode = .inactive

    var body: some View {
        Form {
            header
            if let listFooter {
                Section {
                    rows
                } footer: {
                    Text(listFooter)
                }
            } else {
                Section {
                    rows
                }
            }
            trailer
        }
        .scrollContentBackground(.hidden)
        .background(HearthColor.paper)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                EditButton()
                    .disabled(items.isEmpty && !editMode.isEditing)
            }
        }
        .environment(\.editMode, $editMode)
        .onChange(of: items.isEmpty) { _, isEmpty in
            editMode = MemoryPage.editMode(editMode, whenListIsEmpty: isEmpty)
        }
    }

    /// The rows, or the line that stands for them.
    @ViewBuilder private var rows: some View {
        ForEach(items) { item in
            row(item)
                .contextMenu {
                    Button(role: .destructive, action: { Task { await deleteAction(item.id) } }, label: {
                        Label(Strings.delete, systemImage: "trash")
                    })
                }
                .accessibilityAction(named: Strings.delete) {
                    Task { await deleteAction(item.id) }
                }
        }
        .onDelete { offsets in
            let ids = offsets.map { items[$0].id }
            Task {
                for id in ids {
                    await deleteAction(id)
                }
            }
        }
        // A row of a list keeps its height however small its content, so the line is left out, not hidden.
        if items.isEmpty {
            Text(emptyText)
                .foregroundStyle(HearthColor.mute)
                .deleteDisabled(true)
        }
    }
}

extension SettingsListPage where Trailer == EmptyView {
    /// A page with nothing below its list.
    init(
        title: String,
        items: [Item],
        emptyText: String,
        listFooter: String? = nil,
        deleteAction: @escaping (Item.ID) async -> Void,
        @ViewBuilder header: () -> Header,
        @ViewBuilder row: @escaping (Item) -> Row
    ) {
        self.init(title: title, items: items, emptyText: emptyText, listFooter: listFooter, deleteAction: deleteAction, header: header, row: row) {
            EmptyView()
        }
    }
}

/// A row of a list of saved things that have a name: the name over the start of what it holds, and a line of small
/// print where there is one. Tapping it puts it in the page's fields, to be changed.
struct SavedItemRow: View {
    let name: String
    /// What the thing holds, of which two lines are shown.
    let detail: String
    /// The small print beneath, which goes when it is empty; `nil` for a list whose rows never have any.
    var caption: String?
    /// What VoiceOver reads after the name.
    let accessibilityValue: String
    let accessibilityHint: String
    let editAction: () -> Void

    var body: some View {
        Button(action: editAction, label: {
            VStack(alignment: .leading, spacing: HearthSpacing.s2) {
                Text(name)
                    .font(.hearth(.body))
                    .foregroundStyle(HearthColor.ink)
                Text(detail)
                    .font(.hearth(.footnote))
                    .foregroundStyle(HearthColor.mute)
                    .lineLimit(2)
                if let caption {
                    Text(caption)
                        .font(.hearth(.caption))
                        .foregroundStyle(HearthColor.mute)
                        .lineLimit(1)
                        .folded(caption.isEmpty)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        })
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(accessibilityHint)
    }
}

/// The last rows and the footer of the fields that add to a list or change one of its entries: the button that
/// keeps what was written, Cancel while an entry is being changed, and why it could not be kept.
struct ListEditorButtons: View {
    let saveTitle: String
    let canSave: Bool
    let isEditing: Bool
    let saveAction: () async -> Void
    let cancelAction: () -> Void

    var body: some View {
        Button(saveTitle) { Task { await saveAction() } }
            .foregroundStyle(HearthColor.pine)
            .disabled(!canSave)
            .accessibilityLabel(saveTitle)
        // Left out, not hidden, as a row of a list keeps its height.
        if isEditing {
            Button(Strings.cancel, action: cancelAction)
                .foregroundStyle(HearthColor.mute)
                .accessibilityLabel(Strings.cancel)
        }
    }
}

/// Why what was written could not be kept, for the footer of the fields; folded away while there is nothing to say.
struct ListEditorError: View {
    let message: String?

    var body: some View {
        Label(message ?? "", systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(HearthColor.danger)
            .folded(message == nil)
    }
}
