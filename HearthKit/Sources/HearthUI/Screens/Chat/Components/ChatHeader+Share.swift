import HearthDomain
import SwiftUI

// What Share offers for the open chat: its text, as before, or a file of it, as a PDF or a web page.
extension ChatHeader {
    /// The three ways to share the chat. Its text is shared at once; a file is made first, and the share sheet opens
    /// from `shareAnchor` when it is ready. While a file is being made or shared neither kind of file can be asked for again.
    @ViewBuilder var shareChoices: some View {
        let export = presenter.chatExport
        let isBusy = !presenter.canShareChatFile
        ShareLink(item: export, preview: SharePreview(export.title)) {
            Label(Strings.exportText, systemImage: "text.alignleft")
        }
        .accessibilityLabel(Strings.exportText)
        Button(action: { Task { await presenter.shareChatFileAction(.pdf) } }, label: {
            Label(Strings.exportPDF, systemImage: "doc.richtext")
        })
        .disabled(isBusy)
        .accessibilityLabel(Strings.exportPDF)
        Button(action: { Task { await presenter.shareChatFileAction(.webPage) } }, label: {
            Label(Strings.exportWebPage, systemImage: "globe")
        })
        .disabled(isBusy)
        .accessibilityLabel(Strings.exportWebPage)
    }

    /// Where the share sheet for a file of the chat opens from, to be set behind the control that leads to Share.
    var shareAnchor: some View {
        ShareSheetAnchor(file: presenter.viewModel.sharedChatFile) {
            Task { await presenter.chatFileShareEndedAction() }
        }
        .accessibilityHidden(true)
    }
}
