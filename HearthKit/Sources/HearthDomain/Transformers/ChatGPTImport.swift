import CryptoKit
import Foundation
import HearthData

/// Turns the `conversations.json` of a ChatGPT data export into Hearth chats.
///
/// Of each chat only the path that was last shown is taken, and of that only what the user and the assistant
/// wrote as text: instructions, tool calls, code runs, reasoning and hidden messages are passed over, and pictures
/// and files are not brought in. Everything read is kept as plain text and is never acted on. A chat is given an
/// identifier worked out from its identifier in the export, so the same file read twice makes the same chats.
public struct ChatGPTImport: Sendable {
    /// What a file held.
    public struct Result: Sendable, Equatable {
        /// The chats to add, in the file's order. None of them is already held.
        public let conversations: [Conversation]
        /// How many chats of the file are already held, and were left as they are.
        public let alreadyHereCount: Int
        /// How many entries were not chats that could be read, or held nothing the user wrote.
        public let unreadableCount: Int
        /// Whether the file held more new chats than `maximumConversations`, so that some were left for another time.
        public let isCapped: Bool
    }

    /// The most chats taken from one file. The rest are taken when the file is chosen again.
    public static let maximumConversations = 5_000
    /// The most characters kept of one message.
    public static let maximumMessageLength = 100_000

    /// The roles whose messages are kept.
    private static let roles: [String: MessageRole] = ["user": .user, "assistant": .assistant]
    /// The kinds of content that are text the reader saw.
    private static let textKinds: Set<String> = ["text", "multimodal_text"]
    /// Whom a message the reader saw is addressed to.
    private static let everyone = "all"
    /// What everything derived here is named under, so that it cannot meet an identifier made any other way.
    private static let namespace = "hearth.import.chatgpt/"

    /// What stands for a message of the user's that held only pictures, so that the reply to it still makes sense.
    private let pictureLabel: String

    public init(pictureLabel: String) {
        self.pictureLabel = pictureLabel
    }

    /// Reads a file.
    ///
    /// - Parameters:
    ///   - held: The chats already on the device, which are counted and never replaced.
    ///   - now: The time given to a chat that tells none of its own.
    /// - Throws: `ChatImportError.notAnExport` when the file is not a list, or holds nothing that is a chat.
    public func result(from data: Data, held: Set<Conversation.ID> = [], now: Date = Date()) throws(ChatImportError) -> Result {
        guard let export = try? JSONDecoder().decode(ChatGPTExportDTO.self, from: data), !export.conversations.isEmpty else {
            throw .notAnExport
        }
        var conversations: [Conversation] = []
        var seen = held
        var alreadyHereCount = 0
        var unreadableCount = export.unreadableCount
        var isCapped = false
        for dto in export.conversations {
            let id = Self.conversationID(for: dto)
            guard !seen.contains(id) else {
                alreadyHereCount += 1
                continue
            }
            guard let conversation = conversation(from: dto, id: id, now: now) else {
                unreadableCount += 1
                continue
            }
            guard conversations.count < Self.maximumConversations else {
                isCapped = true
                break
            }
            seen.insert(id)
            conversations.append(conversation)
        }
        return Result(conversations: conversations, alreadyHereCount: alreadyHereCount, unreadableCount: unreadableCount, isCapped: isCapped)
    }

    // MARK: One chat

    /// The chat as Hearth keeps it; `nil` when nothing the user wrote is left of it. It is not private, in no
    /// project, and has no model of its own, so it carries on with whichever model is chosen; it is marked as
    /// imported, since nothing in it was typed here.
    private func conversation(from dto: ChatGPTConversationDTO, id: Conversation.ID, now: Date) -> Conversation? {
        let source = Self.sourceID(of: dto)
        let created = dto.createTime.map(Date.init(timeIntervalSince1970:))
        var messages: [Message] = []
        for nodeID in Self.shownPath(in: dto) {
            guard let node = dto.mapping[nodeID]?.message, let role = Self.roles[node.role ?? ""], let text = text(of: node, role: role) else {
                continue
            }
            // A message that tells no time of its own is taken to follow straight on from the one before it.
            let date = node.createTime.map(Date.init(timeIntervalSince1970:)) ?? messages.last?.createdAt ?? created ?? now
            if let last = messages.last, last.role == role {
                // Several messages in a row from one side, as when a reply came in pieces around a tool call, are one.
                messages[messages.count - 1] = last.updating(text: Self.capped(last.text + "\n\n" + text))
            } else {
                messages.append(Message(id: Message.ID(Self.uuid(named: source + "/" + nodeID)), role: role, text: text, createdAt: date))
            }
        }
        guard let firstAsked = messages.first(where: { $0.role == .user }) else {
            return nil
        }
        let createdAt = created ?? messages.first?.createdAt ?? now
        let updatedAt = dto.updateTime.map(Date.init(timeIntervalSince1970:)) ?? messages.last?.createdAt ?? createdAt
        let title = Conversation.renamedTitle(from: dto.title ?? "") ?? Conversation.provisionalTitle(from: firstAsked.text)
        return Conversation(
            id: id, title: title, messages: messages, isImported: true, createdAt: createdAt, updatedAt: max(updatedAt, createdAt)
        )
    }

    /// The text of a message that is to be kept; `nil` for one that is hidden, is not text, is empty, or is a call
    /// the assistant made to a tool, which an export writes as text addressed to the tool and not to everyone.
    private func text(of message: ChatGPTMessageDTO, role: MessageRole) -> String? {
        let isToolCall = role == .assistant && message.recipient.map { $0 != Self.everyone } == true
        guard !message.isHidden, !isToolCall, Self.textKinds.contains(message.contentKind ?? "") else {
            return nil
        }
        let parts = message.textParts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if parts.isEmpty {
            return role == .user && message.hasOtherParts ? pictureLabel : nil
        }
        return Self.capped(parts.joined(separator: "\n\n"))
    }

    private static func capped(_ text: String) -> String {
        String(text.prefix(maximumMessageLength))
    }

    // MARK: The path that was shown

    /// The nodes of the chat as it was last shown, first to last: from `current_node` up through each parent and
    /// turned round, or, in a file that names no current node, from the root down through each last child.
    private static func shownPath(in dto: ChatGPTConversationDTO) -> [String] {
        var path: [String] = []
        var visited = Set<String>()
        if let current = dto.currentNode, dto.mapping[current] != nil {
            var next: String? = current
            while let id = next, let node = dto.mapping[id], visited.insert(id).inserted {
                path.append(id)
                next = node.parent
            }
            return path.reversed()
        }
        // The root is the node with no parent in the tree. Were there several, the first by name that leads anywhere.
        let roots = dto.mapping.filter { $0.value.parent.flatMap { dto.mapping[$0] } == nil }.sorted { $0.key < $1.key }
        var next = (roots.first { !$0.value.children.isEmpty } ?? roots.first)?.key
        while let id = next, let node = dto.mapping[id], visited.insert(id).inserted {
            path.append(id)
            next = node.children.last
        }
        return path
    }

    // MARK: Identifiers

    /// What names the chat in the export. A file that gives a chat no identifier names it by its time and title,
    /// which still makes the same chat of the same file.
    private static func sourceID(of dto: ChatGPTConversationDTO) -> String {
        if let id = dto.id, !id.isEmpty {
            return id
        }
        return "untitled/\(dto.createTime ?? 0)/\(dto.title ?? "")"
    }

    /// The identifier the chat has in Hearth, always the same for the same chat of an export.
    static func conversationID(for dto: ChatGPTConversationDTO) -> Conversation.ID {
        Conversation.ID(uuid(named: sourceID(of: dto)))
    }

    /// A name-based identifier (RFC 4122 version 5, from the SHA-1 of the name), the same on every device.
    static func uuid(named name: String) -> UUID {
        var bytes = Array(Insecure.SHA1.hash(data: Data((namespace + name).utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return NSUUID(uuidBytes: bytes) as UUID
    }
}
