import Foundation
import HearthCore

/// Who wrote a message in a saved conversation.
public enum MessageRole: String, Codable, Sendable {
    case user
    case assistant
}

/// A web page the assistant was given to answer from.
public struct SearchSource: Identifiable, Hashable, Codable, Sendable {
    public let title: String
    public let url: URL
    public let snippet: String

    public var id: URL { url }

    /// Whether a link leads to a web page. Links from a model or a search engine are untrusted,
    /// and any other scheme could place a call or open another app when tapped.
    public static func isWebLink(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "") && url.host() != nil
    }

    public init(title: String, url: URL, snippet: String) {
        self.title = title
        self.url = url
        self.snippet = snippet
    }
}

/// A file attached to a message, reduced to the text read from it.
public struct AttachedDocument: Identifiable, Hashable, Codable, Sendable {
    public typealias ID = Tagged<AttachedDocument, UUID>

    public let id: ID
    public let name: String
    public let text: String

    public init(id: ID = ID(UUID()), name: String, text: String) {
        self.id = id
        self.name = name
        self.text = text
    }
}

/// One attempt at a reply. Asking again keeps the earlier attempts, so they can be looked back at.
public struct ReplyVersion: Hashable, Codable, Sendable {
    public let text: String
    public let thinking: String
    public let thinkingSeconds: Int?
    public let sources: [SearchSource]
    /// The model that wrote the attempt; `nil` for one saved before that was kept.
    public let modelID: ChatModel.ID?
    /// How fast and how long the attempt was; `nil` where the server reported nothing, or the attempt was cut short.
    public let statistics: ReplyStatistics?
    /// The passages of the project's reference files the attempt cited.
    public let documentSources: [DocumentSource]

    public init(
        text: String,
        thinking: String = "",
        thinkingSeconds: Int? = nil,
        sources: [SearchSource] = [],
        modelID: ChatModel.ID? = nil,
        statistics: ReplyStatistics? = nil,
        documentSources: [DocumentSource] = []
    ) {
        self.text = text
        self.thinking = thinking
        self.thinkingSeconds = thinkingSeconds
        self.sources = sources
        self.modelID = modelID
        self.statistics = statistics
        self.documentSources = documentSources
    }

    /// An attempt saved before a field existed is read with that field's default.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            text: try container.decode(String.self, forKey: .text),
            thinking: try container.decodeIfPresent(String.self, forKey: .thinking) ?? "",
            thinkingSeconds: try container.decodeIfPresent(Int.self, forKey: .thinkingSeconds),
            sources: try container.decodeIfPresent([SearchSource].self, forKey: .sources) ?? [],
            modelID: try container.decodeIfPresent(ChatModel.ID.self, forKey: .modelID),
            statistics: try container.decodeIfPresent(ReplyStatistics.self, forKey: .statistics),
            documentSources: try container.decodeIfPresent([DocumentSource].self, forKey: .documentSources) ?? []
        )
    }
}

/// One message of a conversation: what the user sent, or a reply to it.
public struct Message: Identifiable, Hashable, Codable, Sendable {
    public typealias ID = Tagged<Message, UUID>

    public let id: ID
    public let role: MessageRole
    public private(set) var text: String
    /// The model's reasoning before the reply; empty when it did none.
    public private(set) var thinking: String
    /// How long the reasoning took, where known.
    public private(set) var thinkingSeconds: Int?
    /// The web pages the reply was given to answer from.
    public private(set) var sources: [SearchSource]
    /// Photos attached to the message, as JPEG data.
    public let imagesJPEG: [Data]
    public let documents: [AttachedDocument]
    /// The other attempts at this reply, in the order they were made, without the one that is shown.
    public private(set) var otherVersions: [ReplyVersion]
    /// Where the shown attempt stands among them all, counting from zero.
    public private(set) var versionIndex: Int
    /// Whether the reply is a research report, written from pages the app searched for and read. Asking for it
    /// again researches again.
    public let isResearch: Bool
    /// A summary of everything in the conversation before this message, written by the model once the chat had
    /// grown long. A request then carries it and the messages from this one on, in place of the whole chat. It is
    /// never shown as the message's text; `nil` on every message that is not such a checkpoint.
    public private(set) var contextSummary: String?
    /// The model that wrote the shown attempt at a reply; `nil` for the user's messages, and for a reply saved before
    /// that was kept.
    public private(set) var modelID: ChatModel.ID?
    /// How fast and how long the shown attempt at a reply was, from the server's own figures; `nil` for the user's
    /// messages, for a reply the server reported nothing for, and for one that was stopped or failed.
    public private(set) var statistics: ReplyStatistics?
    /// When the user bookmarked the message, to find it again; `nil` for a message that is not bookmarked. It belongs
    /// to the message whichever of its attempts is shown, and goes wherever the message goes.
    public private(set) var bookmarkedAt: Date?
    /// The passages of the project's reference files the shown attempt at a reply cited, each under the number it
    /// was cited by; empty for a reply that was given whole files, or cited none.
    public private(set) var documentSources: [DocumentSource]
    public let createdAt: Date

    public init(
        id: ID = ID(UUID()),
        role: MessageRole,
        text: String,
        thinking: String = "",
        thinkingSeconds: Int? = nil,
        sources: [SearchSource] = [],
        imagesJPEG: [Data] = [],
        documents: [AttachedDocument] = [],
        otherVersions: [ReplyVersion] = [],
        versionIndex: Int = 0,
        isResearch: Bool = false,
        contextSummary: String? = nil,
        modelID: ChatModel.ID? = nil,
        statistics: ReplyStatistics? = nil,
        bookmarkedAt: Date? = nil,
        documentSources: [DocumentSource] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.thinking = thinking
        self.thinkingSeconds = thinkingSeconds
        self.sources = sources
        self.imagesJPEG = imagesJPEG
        self.documents = documents
        self.otherVersions = otherVersions
        self.versionIndex = Self.place(versionIndex, among: otherVersions)
        self.isResearch = isResearch
        self.contextSummary = contextSummary
        self.modelID = modelID
        self.statistics = statistics
        self.bookmarkedAt = bookmarkedAt
        self.documentSources = documentSources
        self.createdAt = createdAt
    }

    /// Messages saved before a field existed are read with that field's default.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(ID.self, forKey: .id),
            role: try container.decode(MessageRole.self, forKey: .role),
            text: try container.decode(String.self, forKey: .text),
            thinking: try container.decodeIfPresent(String.self, forKey: .thinking) ?? "",
            thinkingSeconds: try container.decodeIfPresent(Int.self, forKey: .thinkingSeconds),
            sources: try container.decodeIfPresent([SearchSource].self, forKey: .sources) ?? [],
            imagesJPEG: try container.decodeIfPresent([Data].self, forKey: .imagesJPEG) ?? [],
            documents: try container.decodeIfPresent([AttachedDocument].self, forKey: .documents) ?? [],
            otherVersions: try container.decodeIfPresent([ReplyVersion].self, forKey: .otherVersions) ?? [],
            versionIndex: try container.decodeIfPresent(Int.self, forKey: .versionIndex) ?? 0,
            isResearch: try container.decodeIfPresent(Bool.self, forKey: .isResearch) ?? false,
            contextSummary: try container.decodeIfPresent(String.self, forKey: .contextSummary),
            modelID: try container.decodeIfPresent(ChatModel.ID.self, forKey: .modelID),
            statistics: try container.decodeIfPresent(ReplyStatistics.self, forKey: .statistics),
            bookmarkedAt: try container.decodeIfPresent(Date.self, forKey: .bookmarkedAt),
            documentSources: try container.decodeIfPresent([DocumentSource].self, forKey: .documentSources) ?? [],
            createdAt: try container.decode(Date.self, forKey: .createdAt)
        )
    }

    /// Whether there is anything in the message to send or show.
    public var isEmpty: Bool {
        text.isEmpty && imagesJPEG.isEmpty && documents.isEmpty
    }

    /// A place among the attempts that there is an attempt at, whatever was asked for: the one rule for where the
    /// shown attempt may stand, kept by everything that sets it.
    private static func place(_ index: Int, among others: [ReplyVersion]) -> Int {
        index.clamped(to: 0...others.count)
    }

    /// A copy with the parts that grow while a reply streams in replaced.
    public func updating(text: String? = nil, thinking: String? = nil, thinkingSeconds: Int? = nil, sources: [SearchSource]? = nil) -> Message {
        var copy = self
        copy.text = text ?? self.text
        copy.thinking = thinking ?? self.thinking
        copy.thinkingSeconds = thinkingSeconds ?? self.thinkingSeconds
        copy.sources = sources ?? self.sources
        return copy
    }

    /// The same message as the checkpoint of the given summary of everything before it, or with `nil` as no
    /// checkpoint at all, as when what its summary covered has since changed.
    public func summarising(_ summary: String?) -> Message {
        var copy = self
        copy.contextSummary = summary
        return copy
    }

    /// The same reply with the passages of reference files it cited, settled once the reply is written.
    public func citing(_ documentSources: [DocumentSource]) -> Message {
        var copy = self
        copy.documentSources = documentSources
        return copy
    }

    /// Whether the user bookmarked the message.
    public var isBookmarked: Bool {
        bookmarkedAt != nil
    }

    /// The same message bookmarked at the given moment, or with `nil` not bookmarked.
    public func bookmarked(at date: Date?) -> Message {
        var copy = self
        copy.bookmarkedAt = date
        return copy
    }

    /// The same message showing the given attempt at its reply, in the given place among the others. Asking again
    /// and stepping between attempts are built on it (`Message+Versions`).
    func showing(_ version: ReplyVersion, at index: Int, others: [ReplyVersion]) -> Message {
        var copy = self
        copy.text = version.text
        copy.thinking = version.thinking
        copy.thinkingSeconds = version.thinkingSeconds
        copy.sources = version.sources
        copy.modelID = version.modelID
        copy.statistics = version.statistics
        copy.documentSources = version.documentSources
        copy.otherVersions = others
        copy.versionIndex = Self.place(index, among: others)
        return copy
    }
}
