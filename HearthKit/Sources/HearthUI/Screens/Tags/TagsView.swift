import HearthDomain
import SwiftUI

/// The sheet that tags a chat: a field that adds a tag, and beneath it every tag in use, ticked where the chat
/// carries it. A tap on one gives it to the chat or takes it away, and each change is saved as it is made.
struct TagsView: View {
    let presenter: TagsPresenter

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        @Bindable var viewModel = presenter.viewModel
        let rows = presenter.rows
        let isFull = presenter.isFull
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: HearthSpacing.s16) {
                    field(text: $viewModel.draft, isFull: isFull)
                    tagRows(rows, isFull: isFull)
                        .folded(rows.isEmpty)
                }
                .padding(.horizontal, HearthSpacing.s16)
                .padding(.bottom, HearthSpacing.s16)
            }
        }
        .background(HearthColor.paper.ignoresSafeArea())
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        // A comma typed, or a line break pasted, ends a tag. The field is cut here, in the same turn as the
        // change, and only the saving waits, so that nothing typed meanwhile is written over.
        .onChange(of: viewModel.draft) {
            if let finished = presenter.draftChangedAction() {
                Task { await presenter.addAction(finished) }
            }
        }
        // A sheet whose chat has gone, deleted on another device say, closes.
        .onChange(of: presenter.isChatGone, initial: true) {
            presenter.chatChangedAction()
        }
        // Put away by a swipe, the sheet still adds a tag that was typed and not entered.
        .onDisappear {
            Task { await presenter.dismissedAction() }
        }
        .alert(Strings.errorChangeFailed, isPresented: $viewModel.isShowingSaveFailure) {
            Button(Strings.ok, role: .cancel) {}
        }
    }

    /// The sheet's title in the middle and Done at the trailing edge, which Escape presses too. There is nothing to
    /// cancel, as every change is already saved, and Done first adds a tag typed and not yet entered.
    private var header: some View {
        ZStack {
            Text(Strings.tags)
                .font(.hearth(.headline))
                .foregroundStyle(HearthColor.ink)
                .accessibilityAddTraits(.isHeader)
            Button(action: { Task { await presenter.closeAction() } }, label: {
                Text(Strings.done)
                    .font(.hearth(.body).weight(.semibold))
                    .foregroundStyle(HearthColor.pine)
                    .padding(.horizontal, HearthSpacing.s8)
                    .minimumHitTarget()
                    .hoverHighlight(Capsule())
            })
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, HearthSpacing.s8)
        .padding(.top, HearthSpacing.s16)
        .padding(.bottom, HearthSpacing.s8)
    }

    /// The field a new tag is typed into, which Return adds. Once the chat carries as many tags as it may, the
    /// field cannot be typed into and a line beneath it says why.
    private func field(text: Binding<String>, isFull: Bool) -> some View {
        VStack(alignment: .leading, spacing: HearthSpacing.s8) {
            TextField(Strings.tagAdd, text: text)
                .font(.hearth(.body))
                .foregroundStyle(HearthColor.ink)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($isFieldFocused)
                .onSubmit {
                    if let typed = presenter.submitAction() {
                        Task { await presenter.addAction(typed) }
                    }
                    // The cursor stays in the field, ready for the next tag.
                    isFieldFocused = true
                }
                // What is left of a pasted list can still be read and changed once the chat is full.
                .disabled(isFull && text.wrappedValue.isEmpty)
                .padding(.horizontal, HearthSpacing.s12)
                .padding(.vertical, HearthSpacing.s10)
                .cardSurface()
            Text(Strings.tagLimitNote)
                .font(.hearth(.footnote))
                .foregroundStyle(HearthColor.mute)
                .padding(.horizontal, HearthSpacing.s4)
                .folded(!isFull)
        }
    }

    /// The tags in one card, as they were listed when the sheet opened: those the chat carried, then the rest.
    private func tagRows(_ rows: [TagRowViewConfiguration], isFull: Bool) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                tagRow(row, isFull: isFull)
                Hairline(axis: .horizontal)
                    .padding(.leading, HearthSpacing.s16)
                    .opacity(row.id == rows.last?.id ? 0 : 1)
            }
        }
        .cardSurface(radius: HearthRadius.bubble)
    }

    /// One tag: its name, how many chats carry it, and a tick if this chat does. A tag the chat does not carry
    /// cannot be given to it once it carries as many as it may.
    private func tagRow(_ row: TagRowViewConfiguration, isFull: Bool) -> some View {
        Button(action: {
            Haptics.play(.light)
            Task { await presenter.toggleAction(row) }
        }, label: {
            HStack(spacing: HearthSpacing.s12) {
                Image(systemName: "tag")
                    .font(.hearth(.body))
                    .foregroundStyle(HearthColor.mute)
                    .frame(width: HearthSpacing.s24)
                    .accessibilityHidden(true)
                Text(row.name)
                    .font(.hearth(.body))
                    .foregroundStyle(HearthColor.ink)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(row.count, format: .number)
                    .font(.hearth(.footnote))
                    .foregroundStyle(HearthColor.mute)
                Image(systemName: "checkmark")
                    .font(.hearth(.body).weight(.semibold))
                    .foregroundStyle(HearthColor.pine)
                    .opacity(row.isOn ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, HearthSpacing.s16)
            .padding(.vertical, HearthSpacing.s12)
            .contentShape(Rectangle())
        })
        .buttonStyle(.plain)
        .disabled(isFull && !row.isOn)
        .accessibilityLabel(row.name)
        .accessibilityValue(Strings.tagChatCount(row.count))
        .accessibilityAddTraits(row.isOn ? .isSelected : [])
    }
}
