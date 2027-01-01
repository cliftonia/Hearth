import CoreTransferable
import HearthDomain

/// A conversation as it is shared. It is held as it stands and written out as Markdown only when the share takes
/// it, so that showing a Share button costs the same however long the chat is and however often it is redrawn.
struct ChatExport: Transferable {
    /// The conversation to share; `nil` for one that is no longer kept, which shares as nothing.
    let conversation: Conversation?

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation { $0.markdown }
    }

    /// What the share sheet calls it: the chat's title, or the name of a chat that has none yet.
    var title: String {
        conversation.flatMap { $0.title.isEmpty ? nil : $0.title } ?? Strings.newChat
    }

    /// The conversation as Markdown.
    var markdown: String {
        let exporter = ConversationExporter(userLabel: Strings.exportUser, assistantLabel: Strings.brand, untitled: Strings.newChat, files: .app)
        return conversation.map(exporter.markdown(for:)) ?? ""
    }
}
