import Foundation

// The shapes Hearth Hub exchanges, as written down in the hub's docs/WIRE_FORMAT.md. Times are `Date`s, read and
// written in the wire form by `WireTime.encoder()` and `WireTime.decoder()`.

/// What `GET /health` answers.
public struct SyncHealthDTO: Codable, Sendable, Equatable {
    public let ok: Bool
    public let seq: Int
    public let hubId: String
    public let authRequired: Bool?

    public init(ok: Bool, seq: Int, hubId: String, authRequired: Bool?) {
        self.ok = ok
        self.seq = seq
        self.hubId = hubId
        self.authRequired = authRequired
    }
}

/// One item as the hub holds it, in the list of changes and in the answer to a `PUT`.
public struct SyncEnvelopeDTO: Codable, Sendable, Equatable {
    public let kind: String
    public let id: String
    public let updatedAt: Date
    public let updatedBy: String
    public let deleted: Bool
    /// The item itself, kept as raw JSON until its kind is known; `{}` in a tombstone.
    public let body: JSONValue?
    public let seq: Int

    public init(kind: String, id: String, updatedAt: Date, updatedBy: String, deleted: Bool, body: JSONValue?, seq: Int) {
        self.kind = kind
        self.id = id
        self.updatedAt = updatedAt
        self.updatedBy = updatedBy
        self.deleted = deleted
        self.body = body
        self.seq = seq
    }
}

/// One page of `GET /v1/changes`.
public struct SyncChangesDTO: Codable, Sendable, Equatable {
    public let hubId: String
    public let items: [SyncEnvelopeDTO]
    /// The cursor to ask from next.
    public let next: Int
    public let hasMore: Bool

    public init(hubId: String, items: [SyncEnvelopeDTO], next: Int, hasMore: Bool) {
        self.hubId = hubId
        self.items = items
        self.next = next
        self.hasMore = hasMore
    }
}

/// The body of `PUT /v1/items/<kind>/<id>`.
public struct SyncPutDTO: Codable, Sendable, Equatable {
    public let updatedAt: Date
    public let updatedBy: String
    public let deleted: Bool
    public let body: JSONValue?

    public init(updatedAt: Date, updatedBy: String, deleted: Bool, body: JSONValue?) {
        self.updatedAt = updatedAt
        self.updatedBy = updatedBy
        self.deleted = deleted
        self.body = body
    }
}

/// What the hub answered to a `PUT`: kept, refused for a newer item it holds, or refused as too large.
public enum SyncPutResultDTO: Sendable, Equatable {
    case accepted(SyncEnvelopeDTO)
    /// The hub holds a newer version, which the device is to take instead.
    case conflict(SyncEnvelopeDTO)
    /// The item is larger than the hub takes, so it was not sent.
    case tooLarge
}

/// The answer to a `PUT`, accepted or not.
struct SyncPutAnswerDTO: Decodable {
    let accepted: Bool
    let item: SyncEnvelopeDTO
}

// MARK: - Bodies

/// A conversation's body, schema 1. Optional fields are optional here so that a body missing them still reads.
public struct ConversationBodyDTO: Codable, Sendable, Equatable {
    public enum CodingKeys: String, CodingKey, CaseIterable {
        case schema, title, modelId, isPinned, projectId, createdAt, lastActivityAt, messages, branches, persona, isImported, tags
    }

    public let schema: Int
    public let title: String?
    public let modelId: String?
    public let isPinned: Bool?
    public let projectId: String?
    public let createdAt: Date
    public let lastActivityAt: Date?
    public let messages: [MessageDTO]?
    /// The other versions of the chat, set aside when a message was edited; left out of a chat that has none.
    public let branches: [MessageBranchDTO]?
    /// The role the chat was given when a persona was chosen for it; left out of a chat that has none.
    public let persona: ChatPersonaDTO?
    /// Whether the chat was brought in from another service's export; left out of a chat that was not.
    public let isImported: Bool?
    /// The labels the user gave the chat, in the order they were added; left out of a chat that has none. An app
    /// that does not know the field carries it back unread, as it does every field it does not know.
    public let tags: [String]?

    public init(
        schema: Int, title: String?, modelId: String?, isPinned: Bool?, projectId: String?,
        createdAt: Date, lastActivityAt: Date?, messages: [MessageDTO]?, branches: [MessageBranchDTO]? = nil,
        persona: ChatPersonaDTO? = nil, isImported: Bool? = nil, tags: [String]? = nil
    ) {
        self.schema = schema
        self.title = title
        self.modelId = modelId
        self.isPinned = isPinned
        self.projectId = projectId
        self.createdAt = createdAt
        self.lastActivityAt = lastActivityAt
        self.messages = messages
        self.branches = branches
        self.persona = persona
        self.isImported = isImported
        self.tags = tags
    }
}

/// The role a chat was given: a copy of a persona's name and instructions as they stood when it was chosen.
public struct ChatPersonaDTO: Codable, Sendable, Equatable {
    public let name: String?
    public let instructions: String?

    public init(name: String?, instructions: String?) {
        self.name = name
        self.instructions = instructions
    }
}

/// The messages that followed one point of a conversation before the first of them was edited.
public struct MessageBranchDTO: Codable, Sendable, Equatable {
    public let id: String
    /// The message the branch follows; left out when it takes the place of the conversation's first message.
    public let parentId: String?
    public let messages: [MessageDTO]

    public init(id: String, parentId: String?, messages: [MessageDTO]) {
        self.id = id
        self.parentId = parentId
        self.messages = messages
    }
}

/// One message of a conversation's body.
public struct MessageDTO: Codable, Sendable, Equatable {
    public enum CodingKeys: String, CodingKey, CaseIterable {
        case id, role, text, thinking, thinkingSeconds, sources, images, documents, otherVersions, versionIndex, isResearch, createdAt
        case contextSummary, modelId, statistics, bookmarkedAt, documentSources
    }

    public let id: String
    public let role: String
    public let text: String?
    public let thinking: String?
    public let thinkingSeconds: Int?
    public let sources: [SearchSourceDTO]?
    /// JPEG pictures, Base64 on the wire.
    public let images: [Data]?
    public let documents: [DocumentDTO]?
    public let otherVersions: [ReplyVersionDTO]?
    public let versionIndex: Int?
    public let isResearch: Bool?
    public let createdAt: Date
    /// A summary of the conversation before this message, on the message a long chat is now sent from; left out
    /// of every other message.
    public let contextSummary: String?
    /// The model that wrote the shown attempt at a reply; left out of the user's messages and of older replies.
    public let modelId: String?
    /// How fast and how long the shown attempt was, as the server reported it; left out where it reported nothing.
    public let statistics: ReplyStatisticsDTO?
    /// When the user bookmarked the message; left out of a message that is not bookmarked.
    public let bookmarkedAt: Date?
    /// The passages of a project's reference files the shown attempt cited; left out of a message that cited none.
    /// An app that does not know the field carries it back unread, as it does every field it does not know.
    public let documentSources: [DocumentSourceDTO]?

    public init(
        id: String, role: String, text: String?, thinking: String?, thinkingSeconds: Int?, sources: [SearchSourceDTO]?, images: [Data]?,
        documents: [DocumentDTO]?, otherVersions: [ReplyVersionDTO]?, versionIndex: Int?, isResearch: Bool?, createdAt: Date,
        contextSummary: String? = nil, modelId: String? = nil, statistics: ReplyStatisticsDTO? = nil, bookmarkedAt: Date? = nil,
        documentSources: [DocumentSourceDTO]? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.thinking = thinking
        self.thinkingSeconds = thinkingSeconds
        self.sources = sources
        self.images = images
        self.documents = documents
        self.otherVersions = otherVersions
        self.versionIndex = versionIndex
        self.isResearch = isResearch
        self.createdAt = createdAt
        self.contextSummary = contextSummary
        self.modelId = modelId
        self.statistics = statistics
        self.bookmarkedAt = bookmarkedAt
        self.documentSources = documentSources
    }
}

/// An earlier or later attempt at a reply.
public struct ReplyVersionDTO: Codable, Sendable, Equatable {
    public let text: String?
    public let thinking: String?
    public let thinkingSeconds: Int?
    public let sources: [SearchSourceDTO]?
    /// The model that wrote the attempt; left out of one made before that was kept.
    public let modelId: String?
    /// How fast and how long the attempt was; left out where the server reported nothing.
    public let statistics: ReplyStatisticsDTO?
    /// The passages of a project's reference files the attempt cited; left out of one that cited none.
    public let documentSources: [DocumentSourceDTO]?

    public init(
        text: String?, thinking: String?, thinkingSeconds: Int?, sources: [SearchSourceDTO]?, modelId: String? = nil,
        statistics: ReplyStatisticsDTO? = nil, documentSources: [DocumentSourceDTO]? = nil
    ) {
        self.text = text
        self.thinking = thinking
        self.thinkingSeconds = thinkingSeconds
        self.sources = sources
        self.modelId = modelId
        self.statistics = statistics
        self.documentSources = documentSources
    }
}

/// The figures a server reported for one attempt at a reply. Every one is left out where it is not known.
public struct ReplyStatisticsDTO: Codable, Sendable, Equatable {
    /// How many tokens the model wrote.
    public let outputTokens: Int?
    /// How long the model took to write them, in seconds.
    public let generationSeconds: Double?
    /// How many tokens the model was given to read.
    public let promptTokens: Int?
    /// How long the first word took to arrive after the reply was asked for, in seconds.
    public let firstWordSeconds: Double?

    public init(outputTokens: Int?, generationSeconds: Double?, promptTokens: Int?, firstWordSeconds: Double?) {
        self.outputTokens = outputTokens
        self.generationSeconds = generationSeconds
        self.promptTokens = promptTokens
        self.firstWordSeconds = firstWordSeconds
    }
}

/// A web page a reply was written from.
public struct SearchSourceDTO: Codable, Sendable, Equatable {
    public let title: String?
    public let url: String
    public let snippet: String?

    public init(title: String?, url: String, snippet: String?) {
        self.title = title
        self.url = url
        self.snippet = snippet
    }
}

/// A passage of a project's reference file that a reply cited. Every field is optional here so that a message
/// holding one this app cannot make sense of still reads; such a one is passed over.
public struct DocumentSourceDTO: Codable, Sendable, Equatable {
    /// The number the reply cites it by, as `[3]`.
    public let number: Int?
    /// The file's identifier among the project's `documents`.
    public let documentId: String?
    public let name: String?
    /// The page the passage begins on, counting from one; left out for a file without pages.
    public let page: Int?
    /// Where the passage stands among the file's passages, counting from one.
    public let ordinal: Int?
    /// The passage's first words, on one line.
    public let excerpt: String?

    public init(number: Int?, documentId: String?, name: String?, page: Int?, ordinal: Int?, excerpt: String?) {
        self.number = number
        self.documentId = documentId
        self.name = name
        self.page = page
        self.ordinal = ordinal
        self.excerpt = excerpt
    }
}

/// A file reduced to its text, attached to a message or kept by a project.
public struct DocumentDTO: Codable, Sendable, Equatable {
    public enum CodingKeys: String, CodingKey, CaseIterable {
        case id, name, text
    }

    public let id: String
    public let name: String?
    public let text: String?

    public init(id: String, name: String?, text: String?) {
        self.id = id
        self.name = name
        self.text = text
    }
}

/// A project's body, schema 1.
public struct ProjectBodyDTO: Codable, Sendable, Equatable {
    public enum CodingKeys: String, CodingKey, CaseIterable {
        case schema, name, instructions, documents, createdAt
    }

    public let schema: Int
    public let name: String?
    public let instructions: String?
    public let documents: [DocumentDTO]?
    public let createdAt: Date

    public init(schema: Int, name: String?, instructions: String?, documents: [DocumentDTO]?, createdAt: Date) {
        self.schema = schema
        self.name = name
        self.instructions = instructions
        self.documents = documents
        self.createdAt = createdAt
    }
}

/// A memory's body, schema 1.
public struct MemoryBodyDTO: Codable, Sendable, Equatable {
    public enum CodingKeys: String, CodingKey, CaseIterable {
        case schema, text, isFromUser, createdAt
    }

    public let schema: Int
    public let text: String
    public let isFromUser: Bool?
    public let createdAt: Date

    public init(schema: Int, text: String, isFromUser: Bool?, createdAt: Date) {
        self.schema = schema
        self.text = text
        self.isFromUser = isFromUser
        self.createdAt = createdAt
    }
}
