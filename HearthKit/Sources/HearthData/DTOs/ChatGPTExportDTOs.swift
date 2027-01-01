import Foundation

// The shapes of `conversations.json` in a ChatGPT data export. The format has changed over time and is not
// promised to stay as it is, so everything is read tolerantly: a part that is missing or of another type is read
// as absent, and one chat that cannot be read does not stop the others. Nothing here is ever sent anywhere.

/// The whole file: a list of chats.
public struct ChatGPTExportDTO: Decodable, Sendable {
    /// The chats that could be read, in the file's order.
    public let conversations: [ChatGPTConversationDTO]
    /// How many entries of the list were not chats that could be read.
    public let unreadableCount: Int

    public init(conversations: [ChatGPTConversationDTO], unreadableCount: Int = 0) {
        self.conversations = conversations
        self.unreadableCount = unreadableCount
    }

    /// - Throws: When the file is not a list at all.
    public init(from decoder: any Decoder) throws {
        var list = try decoder.unkeyedContainer()
        var conversations: [ChatGPTConversationDTO] = []
        var unreadableCount = 0
        while !list.isAtEnd {
            if let conversation = try? list.decode(ChatGPTConversationDTO.self) {
                conversations.append(conversation)
            } else {
                // A failed read leaves the list where it was, so the entry is stepped over.
                _ = try list.decode(ChatGPTSkippedDTO.self)
                unreadableCount += 1
            }
        }
        self.init(conversations: conversations, unreadableCount: unreadableCount)
    }
}

/// One chat: its name, its times, and every message ever written in it as a tree, of which one path is the chat
/// as it was last shown.
public struct ChatGPTConversationDTO: Decodable, Sendable {
    /// The chat's identifier, from `conversation_id` or, in files that have none, `id`.
    public let id: String?
    public let title: String?
    /// Seconds since 1970.
    public let createTime: Double?
    public let updateTime: Double?
    /// The last message of the path that was shown.
    public let currentNode: String?
    /// Every node of the tree, by its identifier.
    public let mapping: [String: ChatGPTNodeDTO]

    private enum CodingKeys: String, CodingKey {
        case id, title, mapping
        case conversationID = "conversation_id"
        case createTime = "create_time"
        case updateTime = "update_time"
        case currentNode = "current_node"
    }

    /// - Throws: When there is no tree of messages, which is what makes an entry a chat.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mapping = try container.decode([String: ChatGPTNodeDTO].self, forKey: .mapping)
        id = (try? container.decode(String.self, forKey: .conversationID)) ?? (try? container.decode(String.self, forKey: .id))
        title = try? container.decode(String.self, forKey: .title)
        createTime = container.lenientSeconds(forKey: .createTime)
        updateTime = container.lenientSeconds(forKey: .updateTime)
        currentNode = try? container.decode(String.self, forKey: .currentNode)
    }
}

/// One node of a chat's tree. It may hold no message, as the root does.
public struct ChatGPTNodeDTO: Decodable, Sendable {
    public let parent: String?
    public let children: [String]
    public let message: ChatGPTMessageDTO?

    private enum CodingKeys: String, CodingKey {
        case parent, children, message
    }

    /// Never throws: a node that cannot be read is one with no message and no links.
    public init(from decoder: any Decoder) throws {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        parent = try? container?.decode(String.self, forKey: .parent)
        children = (try? container?.decode([String].self, forKey: .children)) ?? []
        message = try? container?.decode(ChatGPTMessageDTO.self, forKey: .message)
    }
}

/// One message of a chat, reduced to what an import reads.
public struct ChatGPTMessageDTO: Decodable, Sendable {
    /// Who wrote it: `user`, `assistant`, `system` or `tool`.
    public let role: String?
    /// Seconds since 1970.
    public let createTime: Double?
    /// What the content is: `text`, `multimodal_text`, `code`, `thoughts` and others.
    public let contentKind: String?
    /// Whom the message is addressed to: `all` for one the reader saw, or the name of a tool for a call the
    /// assistant made to it, which is written as text all the same. `nil` where the file does not say.
    public let recipient: String?
    /// The parts of the content that are text, in order, the words of a part spoken aloud among them.
    public let textParts: [String]
    /// Whether the content had parts that are neither, such as a picture.
    public let hasOtherParts: Bool
    /// Whether the message was kept from the reader, as the instructions a chat begins with are.
    public let isHidden: Bool

    private enum CodingKeys: String, CodingKey {
        case author, content, metadata, recipient
        case createTime = "create_time"
    }

    private enum AuthorKeys: String, CodingKey {
        case role
    }

    private enum ContentKeys: String, CodingKey {
        case parts, text
        case contentKind = "content_type"
    }

    private enum MetadataKeys: String, CodingKey {
        case isHidden = "is_visually_hidden_from_conversation"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let author = try? container.nestedContainer(keyedBy: AuthorKeys.self, forKey: .author)
        let content = try? container.nestedContainer(keyedBy: ContentKeys.self, forKey: .content)
        let metadata = try? container.nestedContainer(keyedBy: MetadataKeys.self, forKey: .metadata)
        role = try? author?.decode(String.self, forKey: .role)
        createTime = container.lenientSeconds(forKey: .createTime)
        contentKind = try? content?.decode(String.self, forKey: .contentKind)
        recipient = try? container.decode(String.self, forKey: .recipient)
        isHidden = (try? metadata?.decode(Bool.self, forKey: .isHidden)) ?? false
        var textParts: [String] = []
        var hasOtherParts = false
        if var parts = try? content?.nestedUnkeyedContainer(forKey: .parts) {
            while !parts.isAtEnd {
                if let text = try? parts.decode(String.self) {
                    textParts.append(text)
                } else if let spoken = try parts.decode(ChatGPTSpokenPartDTO.self).text {
                    // A voice chat keeps what was said as a part of its own, beside the sound.
                    textParts.append(spoken)
                } else {
                    hasOtherParts = true
                }
            }
        } else if let text = try? content?.decode(String.self, forKey: .text) {
            // Some files write a message's text on its own, with no list of parts.
            textParts = [text]
        }
        self.textParts = textParts
        self.hasOtherParts = hasOtherParts
    }
}

/// A part of a message that is not plain text, read for the words of one that was spoken aloud. It reads any
/// part without failing, so that it always steps over the entry: `text` is `nil` for every other kind of part.
private struct ChatGPTSpokenPartDTO: Decodable {
    /// What was said, for a part of the kind `audio_transcription`.
    let text: String?

    private enum CodingKeys: String, CodingKey {
        case text
        case contentKind = "content_type"
    }

    init(from decoder: any Decoder) throws {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        let kind = try? container?.decode(String.self, forKey: .contentKind)
        text = kind == "audio_transcription" ? try? container?.decode(String.self, forKey: .text) : nil
    }
}

/// Anything at all, read and thrown away, to step over an entry of a list that is not what was looked for.
private struct ChatGPTSkippedDTO: Decodable {
    init(from decoder: any Decoder) throws {}
}

private extension KeyedDecodingContainer {
    /// A time written as a number, or as a number in quotes; `nil` for anything else.
    func lenientSeconds(forKey key: Key) -> Double? {
        if let seconds = try? decode(Double.self, forKey: key) {
            return seconds.isFinite ? seconds : nil
        }
        return (try? decode(String.self, forKey: key)).flatMap(Double.init).flatMap { $0.isFinite ? $0 : nil }
    }
}
