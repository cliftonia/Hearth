import Foundation
import HearthCore
import HearthData

/// Why a received item could not be read into the app's models.
public enum SyncMappingError: Error, Sendable, Equatable {
    /// An identifier that should be a UUID is not one.
    case invalidIdentifier
    /// A message's role is not one this app knows.
    case unknownRole
    /// A task's schedule is of a kind this app does not know, or is missing what its kind needs.
    case invalidSchedule
    /// A task names no model to run with.
    case missingModel
}

// MARK: - From the wire

public extension Conversation {
    /// A conversation from its synced body. A synced conversation is never private.
    ///
    /// - Parameters:
    ///   - id: The item's identifier, from its envelope.
    ///   - modifiedAt: The envelope's `updatedAt`.
    ///   - taskID: The task the hub filed it for, read from the body's `taskId`, which schema 1 does not define.
    init(from dto: ConversationBodyDTO, id: Conversation.ID, modifiedAt: Date, taskID: ScheduledTask.ID? = nil) throws {
        self.init(
            id: id,
            title: dto.title ?? "",
            modelID: dto.modelId.map { ChatModel.ID($0) },
            messages: try (dto.messages ?? []).map(Message.init(from:)),
            branches: try (dto.branches ?? []).compactMap { try MessageBranch(from: $0) },
            isPinned: dto.isPinned ?? false,
            isPrivate: false,
            projectID: dto.projectId.flatMap { UUID(uuidString: $0) }.map { Project.ID($0) },
            taskID: taskID,
            persona: dto.persona.flatMap(ChatPersona.init(from:)),
            isImported: dto.isImported ?? false,
            tags: dto.tags ?? [],
            createdAt: dto.createdAt,
            updatedAt: dto.lastActivityAt ?? dto.createdAt,
            modifiedAt: modifiedAt
        )
    }
}

public extension ChatPersona {
    /// A chat's persona from its synced form; `nil` for one with no instructions, which no app writes.
    init?(from dto: ChatPersonaDTO) {
        guard let instructions = dto.instructions, !instructions.isEmpty else {
            return nil
        }
        self.init(name: dto.name ?? "", instructions: instructions)
    }
}

public extension MessageBranch {
    /// A branch from its synced form; `nil` for one with no messages, which no app writes. Fails on an identifier
    /// that is not a UUID.
    init?(from dto: MessageBranchDTO) throws {
        guard let uuid = UUID(uuidString: dto.id) else {
            throw SyncMappingError.invalidIdentifier
        }
        let parentID = try dto.parentId.map { text in
            guard let parent = UUID(uuidString: text) else {
                throw SyncMappingError.invalidIdentifier
            }
            return Message.ID(parent)
        }
        let messages = try dto.messages.map(Message.init(from:))
        guard !messages.isEmpty else {
            return nil
        }
        self.init(id: ID(uuid), parentID: parentID, messages: messages)
    }
}

public extension Message {
    /// A message from its synced form. Fails on an identifier that is not a UUID or a role this app does not know.
    init(from dto: MessageDTO) throws {
        guard let uuid = UUID(uuidString: dto.id) else {
            throw SyncMappingError.invalidIdentifier
        }
        guard let role = MessageRole(rawValue: dto.role) else {
            throw SyncMappingError.unknownRole
        }
        self.init(
            id: ID(uuid),
            role: role,
            text: dto.text ?? "",
            thinking: dto.thinking ?? "",
            thinkingSeconds: dto.thinkingSeconds,
            sources: (dto.sources ?? []).compactMap(SearchSource.init(from:)),
            imagesJPEG: dto.images ?? [],
            documents: (dto.documents ?? []).map(AttachedDocument.init(from:)),
            otherVersions: (dto.otherVersions ?? []).map(ReplyVersion.init(from:)),
            versionIndex: dto.versionIndex ?? 0,
            isResearch: dto.isResearch ?? false,
            contextSummary: dto.contextSummary,
            modelID: dto.modelId.map { ChatModel.ID($0) },
            statistics: dto.statistics.flatMap(ReplyStatistics.init(from:)),
            bookmarkedAt: dto.bookmarkedAt,
            documentSources: (dto.documentSources ?? []).compactMap(DocumentSource.init(from:)),
            createdAt: dto.createdAt
        )
    }
}

public extension ReplyVersion {
    init(from dto: ReplyVersionDTO) {
        self.init(
            text: dto.text ?? "",
            thinking: dto.thinking ?? "",
            thinkingSeconds: dto.thinkingSeconds,
            sources: (dto.sources ?? []).compactMap(SearchSource.init(from:)),
            modelID: dto.modelId.map { ChatModel.ID($0) },
            statistics: dto.statistics.flatMap(ReplyStatistics.init(from:)),
            documentSources: (dto.documentSources ?? []).compactMap(DocumentSource.init(from:))
        )
    }
}

public extension DocumentSource {
    /// A cited passage from its synced form; `nil` when it has no number or place, or its file's identifier is not
    /// a UUID, which no app writes.
    init?(from dto: DocumentSourceDTO) {
        guard let number = dto.number, let ordinal = dto.ordinal, let uuid = dto.documentId.flatMap(UUID.init(uuidString:)) else {
            return nil
        }
        self.init(number: number, documentID: AttachedDocument.ID(uuid), name: dto.name ?? "", page: dto.page, ordinal: ordinal, excerpt: dto.excerpt ?? "")
    }
}

public extension DocumentSourceDTO {
    init(from source: DocumentSource) {
        self.init(
            number: source.number,
            documentId: source.documentID.rawValue.uuidString.lowercased(),
            name: source.name,
            page: source.page,
            ordinal: source.ordinal,
            excerpt: source.excerpt
        )
    }

    /// The cited passages as they are written: left out altogether where there are none, so that a message
    /// without them is written exactly as it was before the field existed.
    static func list(from sources: [DocumentSource]) -> [DocumentSourceDTO]? {
        sources.isEmpty ? nil : sources.map(DocumentSourceDTO.init(from:))
    }
}

public extension SearchSource {
    /// A source from its synced form; `nil` when its address cannot be read as one, which no app writes.
    init?(from dto: SearchSourceDTO) {
        // A source from another device is only ever a web page: anything else could open an app or a file when tapped.
        guard let url = URL(string: dto.url, encodingInvalidCharacters: false), SearchSource.isWebLink(url) else {
            return nil
        }
        self.init(title: dto.title ?? "", url: url, snippet: dto.snippet ?? "")
    }
}

public extension AttachedDocument {
    /// A document from its synced form. One whose identifier is not a UUID is given a new one.
    init(from dto: DocumentDTO) {
        self.init(id: ID(UUID(uuidString: dto.id) ?? UUID()), name: dto.name ?? "", text: dto.text ?? "")
    }
}

public extension ScheduledTask.ID {
    /// The task a received conversation body names in its `taskId`; `nil` when it names none, or one that is not a
    /// UUID, which no app makes.
    init?(referencedBy body: JSONValue) {
        guard let text = body.objectValue?[SyncWire.taskReferenceField]?.stringValue, let uuid = UUID(uuidString: text) else {
            return nil
        }
        self.init(uuid)
    }
}

// MARK: - To the wire

public extension Conversation {
    /// The body to sync, with the task it was filed for written back as `taskId`, so that it is not lost even when
    /// the fields kept from the hub's copy have been forgotten.
    func syncBody() throws -> JSONValue {
        let written = try SyncWire.json(from: ConversationBodyDTO(from: self))
        guard let taskID, var members = written.objectValue else {
            return written
        }
        members[SyncWire.taskReferenceField] = .string(taskID.rawValue.uuidString.lowercased())
        return .object(members)
    }
}

public extension ConversationBodyDTO {
    init(from conversation: Conversation) {
        self.init(
            schema: SyncWire.schema,
            title: conversation.title,
            modelId: conversation.modelID?.rawValue,
            isPinned: conversation.isPinned,
            projectId: conversation.projectID?.rawValue.uuidString.lowercased(),
            createdAt: conversation.createdAt,
            lastActivityAt: conversation.updatedAt,
            messages: conversation.messages.map(MessageDTO.init(from:)),
            branches: conversation.branches.isEmpty ? nil : conversation.branches.map(MessageBranchDTO.init(from:)),
            persona: conversation.persona.map { ChatPersonaDTO(name: $0.name, instructions: $0.instructions) },
            isImported: conversation.isImported ? true : nil,
            tags: conversation.tags.isEmpty ? nil : conversation.tags
        )
    }
}

public extension MessageBranchDTO {
    init(from branch: MessageBranch) {
        self.init(
            id: branch.id.rawValue.uuidString.lowercased(),
            parentId: branch.parentID?.rawValue.uuidString.lowercased(),
            messages: branch.messages.map(MessageDTO.init(from:))
        )
    }
}

public extension MessageDTO {
    init(from message: Message) {
        self.init(
            id: message.id.rawValue.uuidString.lowercased(),
            role: message.role.rawValue,
            text: message.text,
            thinking: message.thinking,
            thinkingSeconds: message.thinkingSeconds,
            sources: message.sources.map(SearchSourceDTO.init(from:)),
            images: message.imagesJPEG,
            documents: message.documents.map(DocumentDTO.init(from:)),
            otherVersions: message.otherVersions.map(ReplyVersionDTO.init(from:)),
            versionIndex: message.versionIndex,
            isResearch: message.isResearch,
            createdAt: message.createdAt,
            contextSummary: message.contextSummary,
            modelId: message.modelID?.rawValue,
            statistics: message.statistics.map(ReplyStatisticsDTO.init(from:)),
            bookmarkedAt: message.bookmarkedAt,
            documentSources: DocumentSourceDTO.list(from: message.documentSources)
        )
    }
}

public extension ReplyVersionDTO {
    init(from version: ReplyVersion) {
        self.init(
            text: version.text,
            thinking: version.thinking,
            thinkingSeconds: version.thinkingSeconds,
            sources: version.sources.map(SearchSourceDTO.init(from:)),
            modelId: version.modelID?.rawValue,
            statistics: version.statistics.map(ReplyStatisticsDTO.init(from:)),
            documentSources: DocumentSourceDTO.list(from: version.documentSources)
        )
    }
}

public extension SearchSourceDTO {
    init(from source: SearchSource) {
        self.init(title: source.title, url: source.url.absoluteString, snippet: source.snippet)
    }
}

public extension DocumentDTO {
    init(from document: AttachedDocument) {
        self.init(id: document.id.rawValue.uuidString.lowercased(), name: document.name, text: document.text)
    }
}
