import Foundation

/// The fields of a received item that this app does not know, kept so that they go back to the hub unchanged when
/// the item is uploaded again (docs/WIRE_FORMAT.md, section 9).
///
/// They are kept at three places: the top level of the body, each message (by its `id`) and each document (by its
/// `id`). A message is one of the body's own `messages` or one inside a branch (`branches[].messages`); their
/// identifiers are unique across both, so one table holds them all. Anything nested elsewhere is written whole by
/// every client.
public struct SyncUnknownFieldsDTO: Codable, Sendable, Hashable {
    /// The schema of the body they were kept from; the higher of it and the app's own is written back.
    public var schema: Int
    public var body: [String: JSONValue]
    public var messages: [String: [String: JSONValue]]
    public var documents: [String: [String: JSONValue]]

    public init(
        schema: Int = 1,
        body: [String: JSONValue] = [:],
        messages: [String: [String: JSONValue]] = [:],
        documents: [String: [String: JSONValue]] = [:]
    ) {
        self.schema = schema
        self.body = body
        self.messages = messages
        self.documents = documents
    }

    /// Whether there is nothing to give back beyond what this app writes anyway.
    public var isEmpty: Bool {
        schema <= SyncWire.schema && body.isEmpty && messages.isEmpty && documents.isEmpty
    }

    /// Whether any field kept here has a name the app has since come to know, as after an update: at the top level
    /// of the body, in a message or in a document. Such a field is no longer one to carry unread.
    ///
    /// - Parameter known: The body-level fields of the item's kind, such as `SyncWire.conversationFields`.
    public func holdsKnownFields(known: Set<String>) -> Bool {
        !known.isDisjoint(with: body.keys)
            || messages.values.contains { !SyncWire.messageFields.isDisjoint(with: $0.keys) }
            || documents.values.contains { !SyncWire.documentFields.isDisjoint(with: $0.keys) }
    }

    /// The fields of a received body whose names are not among those the app knows for its kind.
    ///
    /// - Parameter known: The body-level fields of the item's kind, such as `SyncWire.conversationFields`.
    public init(from body: JSONValue, known: Set<String>) {
        let members = body.objectValue ?? [:]
        self.init(schema: Int(members["schema"]?.integerValue ?? Int64(SyncWire.schema)))
        self.body = Self.unknown(in: members, known: known)
        collectMessages(from: members)
        for branch in members["branches"]?.arrayValue ?? [] {
            collectMessages(from: branch.objectValue ?? [:])
        }
        collectDocuments(from: members)
    }

    /// The body as this app wrote it, with the kept fields put back wherever the app did not write the same name.
    public func merged(into written: JSONValue) -> JSONValue {
        guard var members = written.objectValue else {
            return written
        }
        if let schema = members["schema"]?.integerValue, Int(schema) < self.schema {
            members["schema"] = .integer(Int64(self.schema))
        }
        members.merge(body) { mine, _ in mine }
        members = withMessages(members)
        if let branches = members["branches"]?.arrayValue {
            members["branches"] = .array(branches.map { branch in
                branch.objectValue.map { .object(withMessages($0)) } ?? branch
            })
        }
        return .object(withDocuments(members))
    }

    /// Keeps the unknown fields of the messages listed in the given object, the body or one of its branches, and of
    /// the documents attached to them.
    private mutating func collectMessages(from fields: [String: JSONValue]) {
        for message in fields["messages"]?.arrayValue ?? [] {
            guard let messageFields = message.objectValue, let id = messageFields["id"]?.stringValue else {
                continue
            }
            let unknown = Self.unknown(in: messageFields, known: SyncWire.messageFields)
            if !unknown.isEmpty {
                messages[id.lowercased()] = unknown
            }
            collectDocuments(from: messageFields)
        }
    }

    /// The given object, the body or one of its branches, with the kept fields put back in each message it lists.
    private func withMessages(_ fields: [String: JSONValue]) -> [String: JSONValue] {
        guard let list = fields["messages"]?.arrayValue else {
            return fields
        }
        var fields = fields
        fields["messages"] = .array(list.map { message in
            guard var messageFields = message.objectValue else {
                return message
            }
            if let id = messageFields["id"]?.stringValue, let kept = messages[id.lowercased()] {
                messageFields.merge(kept) { mine, _ in mine }
            }
            return .object(withDocuments(messageFields))
        })
        return fields
    }

    private mutating func collectDocuments(from fields: [String: JSONValue]) {
        for document in fields["documents"]?.arrayValue ?? [] {
            guard let documentFields = document.objectValue, let id = documentFields["id"]?.stringValue else {
                continue
            }
            let unknown = Self.unknown(in: documentFields, known: SyncWire.documentFields)
            if !unknown.isEmpty {
                documents[id.lowercased()] = unknown
            }
        }
    }

    private func withDocuments(_ fields: [String: JSONValue]) -> [String: JSONValue] {
        guard let list = fields["documents"]?.arrayValue, !documents.isEmpty else {
            return fields
        }
        var fields = fields
        fields["documents"] = .array(list.map { document in
            guard var documentFields = document.objectValue, let id = documentFields["id"]?.stringValue,
                  let kept = documents[id.lowercased()] else {
                return document
            }
            documentFields.merge(kept) { mine, _ in mine }
            return .object(documentFields)
        })
        return fields
    }

    private static func unknown(in fields: [String: JSONValue], known: Set<String>) -> [String: JSONValue] {
        fields.filter { !known.contains($0.key) }
    }
}

/// What this app knows of the wire format, and the conversions between its DTOs and raw JSON.
public enum SyncWire {
    /// The schema this app writes.
    public static let schema = 1
    /// The largest `PUT` body the hub takes, in bytes.
    public static let maximumItemBytes = 20 * 1024 * 1024

    /// The body-level fields the app knows, for each kind.
    public static let conversationFields = Set(ConversationBodyDTO.CodingKeys.allCases.map(\.rawValue))
    public static let projectFields = Set(ProjectBodyDTO.CodingKeys.allCases.map(\.rawValue))
    public static let memoryFields = Set(MemoryBodyDTO.CodingKeys.allCases.map(\.rawValue))
    public static let taskFields = Set(TaskBodyDTO.CodingKeys.allCases.map(\.rawValue))
    /// The field a conversation filed by a scheduled task names its task by. Schema 1 does not define it, so it is
    /// kept with the unknown fields as well as read.
    public static let taskReferenceField = "taskId"
    static let messageFields = Set(MessageDTO.CodingKeys.allCases.map(\.rawValue))
    static let documentFields = Set(DocumentDTO.CodingKeys.allCases.map(\.rawValue))

    /// A DTO as raw JSON, in the wire form.
    public static func json(from value: some Encodable) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: try WireTime.encoder().encode(value))
    }

    /// A DTO read from raw JSON in the wire form.
    public static func decode<Value: Decodable>(_ type: Value.Type, from json: JSONValue) throws -> Value {
        try WireTime.decoder().decode(type, from: try JSONEncoder().encode(json))
    }
}
