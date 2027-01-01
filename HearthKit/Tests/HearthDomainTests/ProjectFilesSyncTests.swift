import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// A project on the wire while its files' texts are kept apart from it on the device: the body is what it always
/// was, texts and all, and what this app does not know of a body is handed back as it came.
@MainActor
struct ProjectFilesSyncTests {
    private struct WireFile: Decodable {
        let id: String
        let put: WireChange
    }

    private struct WireChange: Decodable {
        let body: JSONValue
    }

    private static let projectID = Project.ID(UUID())
    private static let bedsID = "7e2a1b3c-4d5e-4f60-8172-8394a5b6c7d8"
    private static let bookID = "9b1c2d3e-4f50-4a61-9273-a4b5c6d7e8f9"

    /// A project as another app wrote it, with a paged file, and with fields this app has never heard of on the
    /// body and on a file.
    private static let foreignBody: JSONValue = .object([
        "schema": .integer(1),
        "name": .string("Garden"),
        "instructions": .string("Answer for a subtropical climate."),
        "createdAt": .string("2026-11-01T08:00:00.000Z"),
        "colour": .string("green"),
        "documents": .array([
            .object(["id": .string(bedsID), "name": .string("beds.txt"), "text": .string("North bed: tomatoes."), "pinned": .bool(true)]),
            .object(["id": .string(bookID), "name": .string("book.pdf"), "text": .string("Page one.\u{0C}\nPage two.\u{0C}")])
        ])
    ])

    @Test func `the project of the wire examples is written back exactly as it was read`() throws {
        let file = try Spec.load(WireFile.self, "wire/project.json")
        let dto = try SyncWire.decode(ProjectBodyDTO.self, from: file.put.body)
        let files = AttachedDocument.files(from: dto)
        let project = Project(from: dto, files: files, id: Project.ID(try #require(UUID(uuidString: file.id))), updatedAt: Date())

        #expect(project.documents.map(\.name) == ["beds.txt"])
        #expect(project.documents.first?.characterCount == files.first?.text.count)
        #expect(try SyncWire.json(from: ProjectBodyDTO(from: project, files: files)) == file.put.body)
    }

    @Test func `a project from another device keeps its texts apart, and is sent back whole with what this app does not know`() async throws {
        let hub = FakeHub()
        hub.seed(.project(Self.projectID), at: 5, body: Self.foreignBody)
        let device = SyncDevice(hub: hub)

        try await device.syncNow()

        let held = try #require(device.projects.project(for: Self.projectID))
        #expect(held.documents.map(\.name) == ["beds.txt", "book.pdf"])
        #expect(held.documents.map(\.pageCount) == [nil, 2])
        #expect(await device.projects.files(of: held)?.map(\.text) == ["North bed: tomatoes.", "Page one.\u{0C}\nPage two.\u{0C}"])
        // What is saved for the project itself holds no text.
        let saved = try JSONEncoder().encode(try #require(device.projectFiles.value[Self.projectID]))
        #expect(saved.range(of: Data("tomatoes".utf8)) == nil)

        try await device.projects.save(held.updating(name: "Orchard"))
        try await device.syncNow()

        var expected = try #require(Self.foreignBody.objectValue)
        expected["name"] = .string("Orchard")
        #expect(hub.envelope(.project, Self.projectID.rawValue.uuidString)?.body == .object(expected))
    }

    @Test func `a file added on this device is sent with its text, and one removed is sent no more`() async throws {
        let hub = FakeHub()
        let device = SyncDevice(hub: hub)
        let beds = AttachedDocument(name: "beds.txt", text: "Four raised beds.")
        let soil = AttachedDocument(name: "soil.txt", text: "Sandy loam.")
        let project = Project.holding([beds, soil])

        try await device.projects.save(project, adding: [beds, soil])
        try await device.syncNow()
        let first = try #require(hub.envelope(.project, project.id.rawValue.uuidString)?.body?.objectValue?["documents"]?.arrayValue)
        #expect(first.map { $0.objectValue?["text"] } == [.string("Four raised beds."), .string("Sandy loam.")])
        #expect(first.first?.objectValue?.keys.sorted() == ["id", "name", "text"])

        let saved = try #require(device.projects.project(for: project.id))
        try await device.projects.save(saved.updating(documents: [ProjectDocument(describing: soil)]))
        try await device.syncNow()
        let second = try #require(hub.envelope(.project, project.id.rawValue.uuidString)?.body?.objectValue?["documents"]?.arrayValue)
        #expect(second.map { $0.objectValue?["name"] } == [.string("soil.txt")])
    }

    @Test func `a project whose file cannot be read is not sent as though the file were empty`() async throws {
        let hub = FakeHub()
        let device = SyncDevice(hub: hub)
        let lost = AttachedDocument(name: "lost.txt", text: "Nowhere to be found.")
        let project = Project.holding([lost])

        // Saved without the text ever having been written.
        try await device.projects.save(project)
        try await device.syncNow()

        #expect(hub.envelope(.project, project.id.rawValue.uuidString) == nil)
    }

    @Test func `a text that did not change is not written again when its project comes from another device`() async throws {
        let hub = FakeHub()
        hub.seed(.project(Self.projectID), at: 5, body: Self.foreignBody)
        let device = SyncDevice(hub: hub)
        try await device.syncNow()
        // The text is changed behind the store's back, to one of the same length, which the store still takes
        // for the file's own: were it written again, it would be as it came.
        try await device.documents.save("South bed: tomatoes.", Self.projectID, AttachedDocument.ID(try #require(UUID(uuidString: Self.bedsID))))
        var renamed = try #require(Self.foreignBody.objectValue)
        renamed["name"] = .string("Orchard")

        hub.seed(.project(Self.projectID), at: 2_000_000, body: .object(renamed))
        try await device.syncNow()

        let held = try #require(device.projects.project(for: Self.projectID))
        #expect(held.name == "Orchard")
        #expect(await device.projects.files(of: held)?.map(\.text) == ["South bed: tomatoes.", "Page one.\u{0C}\nPage two.\u{0C}"])
    }

    @Test func `a file listed without its text is given it again by the next copy from another device`() async throws {
        let hub = FakeHub()
        hub.seed(.project(Self.projectID), at: 5, body: Self.foreignBody)
        let device = SyncDevice(hub: hub)
        try await device.syncNow()
        // The text is lost behind the store's back, as a file damaged on disk is.
        try await device.documents.delete(Self.projectID, [AttachedDocument.ID(try #require(UUID(uuidString: Self.bedsID)))])
        var renamed = try #require(Self.foreignBody.objectValue)
        renamed["name"] = .string("Orchard")

        hub.seed(.project(Self.projectID), at: 2_000_000, body: .object(renamed))
        try await device.syncNow()

        let held = try #require(device.projects.project(for: Self.projectID))
        #expect(await device.projects.files(of: held)?.map(\.text) == ["North bed: tomatoes.", "Page one.\u{0C}\nPage two.\u{0C}"])
    }

    @Test func `a chat is given the files that can be read when one text is missing, and sync still sends nothing of the project`() async throws {
        let hub = FakeHub()
        let device = SyncDevice(hub: hub)
        let lost = AttachedDocument(name: "lost.txt", text: "Nowhere to be found.")
        let beds = AttachedDocument(name: "beds.txt", text: "Four raised beds.")
        let project = Project.holding([lost, beds])
        try await device.projects.save(project, adding: [beds])

        #expect(await device.projects.readableFiles(of: project) == [beds])
        #expect(await device.projects.files(of: project) == nil)
        try await device.syncNow()
        #expect(hub.envelope(.project, project.id.rawValue.uuidString) == nil)
    }

    // MARK: The passages a reply cited

    private static let cited = DocumentSource(
        number: 2, documentID: AttachedDocument.ID(UUID()), name: "book.pdf", page: 12, ordinal: 40, excerpt: "Slugs ate the lettuce."
    )

    private func chat(citing sources: [DocumentSource]) -> Conversation {
        let reply = Message(role: .assistant, text: "Slugs [2].", documentSources: sources, createdAt: SyncSamples.created)
        return SyncSamples.conversation(title: "Lettuce", messages: [Message(role: .user, text: "What ate it?", createdAt: SyncSamples.created), reply])
    }

    @Test func `the passages a reply cited go to the wire and back with the reply`() throws {
        let conversation = chat(citing: [Self.cited])

        let body = SyncSamples.body(of: conversation)
        let back = try Conversation(from: try SyncWire.decode(ConversationBodyDTO.self, from: body), id: conversation.id, modifiedAt: conversation.modifiedAt)

        let sent = try #require(body.objectValue?["messages"]?.arrayValue?.last?.objectValue?["documentSources"]?.arrayValue?.first?.objectValue)
        #expect(sent["number"] == .integer(2) && sent["name"] == .string("book.pdf") && sent["page"] == .integer(12) && sent["ordinal"] == .integer(40))
        #expect(sent["documentId"] == .string(Self.cited.documentID.rawValue.uuidString.lowercased()))
        #expect(sent["excerpt"] == .string("Slugs ate the lettuce."))
        #expect(back.messages.last?.documentSources == [Self.cited])
        #expect(back.messages.last?.sources.isEmpty == true)
    }

    @Test func `a reply that cited nothing is written without the field, as it was before there was one`() throws {
        let body = SyncSamples.body(of: chat(citing: []))

        let messages = try #require(body.objectValue?["messages"]?.arrayValue)
        #expect(messages.allSatisfy { $0.objectValue?["documentSources"] == nil })
    }

    @Test func `cited passages an older build kept unread are handed back with the chat, and read by a build that knows them`() async throws {
        let hub = FakeHub()
        let full = chat(citing: [Self.cited])
        let body = SyncSamples.body(of: full)
        hub.seed(.conversation(full.id), at: 5, body: body)
        let device = SyncDevice(hub: hub)
        try await device.syncNow()
        // The device as an older build left it: the reply without its cited passages, which that build kept in
        // the journal as a field it did not know.
        let held = try #require(device.conversations.conversation(for: full.id))
        let plain = full.messages.map { Message(id: $0.id, role: $0.role, text: $0.text, createdAt: $0.createdAt) }
        try await device.conversations.applyRemote(held.updating(messages: plain))
        let sent = try #require(body.objectValue?["messages"]?.arrayValue?.last?.objectValue?["documentSources"])
        let key = SyncItemKey.conversation(full.id)
        let replyID = try #require(full.messages.last?.id.rawValue.uuidString.lowercased())
        let kept = SyncUnknownFieldsDTO(messages: [replyID: ["documentSources": sent]])
        device.sync.updateJournal { $0.unknownFields[key] = kept }
        // What that older build would have sent, had the chat been renamed on it: the field put back as it came.
        #expect(kept.merged(into: SyncSamples.body(of: held.updating(messages: plain))) == body)

        try await device.syncNow()

        #expect(device.conversations.conversation(for: full.id)?.messages.last?.documentSources == [Self.cited])
        #expect(device.sync.journal.unknownFields[key] == nil)
    }

    @Test func `a cited passage written in a way this app cannot read does not cost the chat`() throws {
        var body = try #require(SyncSamples.body(of: chat(citing: [Self.cited])).objectValue)
        var messages = try #require(body["messages"]?.arrayValue)
        var reply = try #require(messages.last?.objectValue)
        reply["documentSources"] = .array([.object(["number": .integer(3)]), .object(["name": .string("only a name")])])
        messages[messages.count - 1] = .object(reply)
        body["messages"] = .array(messages)

        let dto = try SyncWire.decode(ConversationBodyDTO.self, from: .object(body))
        let conversation = try Conversation(from: dto, id: Conversation.ID(UUID()), modifiedAt: Date())

        #expect(conversation.messages.count == 2)
        #expect(conversation.messages.last?.documentSources.isEmpty == true)
    }
}
