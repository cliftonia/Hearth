import SwiftUI

/// One blank of a saved prompt, and what has been written in it.
struct PromptBlankField: Identifiable, Equatable {
    /// The blank's name, as the prompt first writes it.
    let name: String
    var value = ""

    /// A name is the same name whatever its case.
    var id: String { name.lowercased() }
}

/// A saved prompt that was chosen and has blanks to ask for.
struct PromptBlanksRequest: Identifiable, Equatable {
    /// The prompt's text, its blanks not yet filled.
    let text: String
    /// The blanks, in the order the prompt has them, each with what has been written in it so far.
    var fields: [PromptBlankField]

    var id: String { text }
}

/// Asks for the blanks of the saved prompt just chosen: a field for each, in the order the prompt has them. Insert
/// writes the prompt out in the composer with the blanks filled, and Cancel leaves the composer as it was.
struct PromptBlanksSheet: View {
    let presenter: ChatPresenter

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The blanks, each with what has been written in it.
    @State private var fields: [PromptBlankField]
    /// The blank being written in.
    @FocusState private var focusedID: PromptBlankField.ID?

    init(presenter: ChatPresenter, request: PromptBlanksRequest) {
        self.presenter = presenter
        _fields = State(initialValue: request.fields)
    }

    var body: some View {
        let lastID = fields.last?.id
        NavigationStack {
            Form {
                Section {
                    ForEach($fields) { $field in
                        blankRow($field, isLast: field.id == lastID)
                    }
                } footer: {
                    Text(Strings.promptBlanksFooter)
                }
            }
            .scrollContentBackground(.hidden)
            .background(HearthColor.paper)
            .navigationTitle(Strings.promptBlanksTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(Strings.cancel, action: presenter.cancelPromptBlanksAction)
                        .foregroundStyle(HearthColor.mute)
                        .accessibilityLabel(Strings.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(Strings.promptBlanksInsert) { presenter.insertPromptBlanksAction(fields) }
                        .fontWeight(.semibold)
                        .foregroundStyle(HearthColor.pine)
                        .accessibilityLabel(Strings.promptBlanksInsert)
                }
            }
        }
        .tint(HearthColor.pine)
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        // The first blank is ready to be written in as the sheet opens.
        .onAppear { focusedID = fields.first?.id }
        // What is written is kept with the chat, so that a sheet shown again, as when the window changes width, has it still.
        .onChange(of: fields) { _, written in presenter.promptBlanksChangedAction(written) }
    }

    /// One blank: its name over the field it is written in. Return goes on to the next blank, and inserts from the last.
    private func blankRow(_ field: Binding<PromptBlankField>, isLast: Bool) -> some View {
        let name = field.wrappedValue.name
        return VStack(alignment: .leading, spacing: HearthSpacing.s4) {
            Text(name)
                .font(.hearth(.footnote))
                .foregroundStyle(HearthColor.mute)
                .accessibilityHidden(true)
            // One line, so that Return is only ever the way on to the next blank and never a line break in this one.
            TextField(name, text: field.value)
                .font(.hearth(.body))
                .foregroundStyle(HearthColor.ink)
                .focused($focusedID, equals: field.id)
                .textInputAutocapitalization(.never)
                .submitLabel(isLast ? .done : .next)
                .onSubmit { submitAction(from: field.id) }
                .accessibilityLabel(name)
        }
    }

    /// Return in a blank: the next blank takes the keyboard, and after the last the prompt is inserted.
    private func submitAction(from id: PromptBlankField.ID) {
        guard let index = fields.firstIndex(where: { $0.id == id }), index + 1 < fields.count else {
            presenter.insertPromptBlanksAction(fields)
            return
        }
        focusedID = fields[index + 1].id
    }
}
