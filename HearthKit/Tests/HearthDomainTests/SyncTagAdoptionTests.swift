import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// Tags that a build from before tags kept for a chat without knowing them, read into the chat by a build that does.
@MainActor
struct SyncTagAdoptionTests {
    /// A device holding one chat as a build from before tags left it: the chat without tags, and those another
    /// device gave it kept unread in the journal, at the stamp the hub holds so that it is not pulled again.
    private func makeTestSubject() async throws -> Fixture {
        let hub = FakeHub()
        let tagged = SyncSamples.conversation(title: "Garden").updating(tags: ["Plants", "to do"])
        hub.seed(.conversation(tagged.id), at: 5, body: SyncSamples.body(of: tagged))
        let device = SyncDevice(hub: hub)
        try await device.syncNow()
        let held = try #require(device.conversations.conversation(for: tagged.id))
        try await device.conversations.applyRemote(held.updating(tags: []))
        let kept = SyncUnknownFieldsDTO(body: ["tags": .array([.string("Plants"), .string("to do")]), "mood": .string("curious")])
        device.sync.updateJournal { $0.unknownFields[.conversation(tagged.id)] = kept }
        return Fixture(device: device, hub: hub, id: tagged.id)
    }

    /// The device, the hub it talks to, and the chat.
    private struct Fixture {
        let device: SyncDevice
        let hub: FakeHub
        let id: Conversation.ID
    }

    @Test func `tags an older build kept unread are read into the chat, without counting as a change, and outlast its next change`() async throws {
        let fixture = try await makeTestSubject()
        let device = fixture.device
        let hub = fixture.hub
        let id = fixture.id
        let before = try #require(device.conversations.conversation(for: id))

        try await device.syncNow()

        let adopted = try #require(device.conversations.conversation(for: id))
        #expect(adopted.tags == ["Plants", "to do"])
        #expect(adopted.modifiedAt == before.modifiedAt)
        #expect(device.sync.journal.unknownFields[.conversation(id)] == SyncUnknownFieldsDTO(body: ["mood": .string("curious")]))

        try await device.conversations.rename(id, to: "Kitchen garden")
        try await device.syncNow()

        let uploaded = try #require(hub.envelope(.conversation, id.rawValue.uuidString)?.body?.objectValue)
        #expect(uploaded["title"] == .string("Kitchen garden") && uploaded["mood"] == .string("curious"))
        #expect(uploaded["tags"] == .array([.string("Plants"), .string("to do")]))
    }

    @Test func `a chat tagged here since the update carries its own tags and the kept ones, its own first, and the hub is sent both`() async throws {
        let fixture = try await makeTestSubject()
        let device = fixture.device
        let hub = fixture.hub
        let id = fixture.id
        try await device.conversations.addTags("seeds, PLANTS", to: id)

        try await device.syncNow()

        #expect(device.conversations.conversation(for: id)?.tags == ["seeds", "PLANTS", "to do"])
        #expect(device.sync.journal.unknownFields[.conversation(id)] == SyncUnknownFieldsDTO(body: ["mood": .string("curious")]))
        let uploaded = try #require(hub.envelope(.conversation, id.rawValue.uuidString)?.body?.objectValue)
        #expect(uploaded["tags"] == .array([.string("seeds"), .string("PLANTS"), .string("to do")]))
        #expect(uploaded["mood"] == .string("curious"))
    }

    @Test func `a chat changed while its kept fields were being read is left as it was changed, and reads them at the next run`() async throws {
        let fixture = try await makeTestSubject()
        let device = fixture.device
        let id = fixture.id
        var isRenamed = false
        // The user renames the chat just as the kept fields are put together away from the main actor.
        device.beforeBusyCheck = {
            guard !isRenamed else {
                return
            }
            isRenamed = true
            Task { try await device.conversations.rename(id, to: "Renamed meanwhile") }
        }

        await device.interactor.adoptKnownFields()

        let untouched = try #require(device.conversations.conversation(for: id))
        #expect(untouched.title == "Renamed meanwhile")
        #expect(untouched.tags.isEmpty)
        #expect(device.sync.journal.unknownFields[.conversation(id)]?.body["tags"] != nil)

        await device.interactor.adoptKnownFields()

        let adopted = try #require(device.conversations.conversation(for: id))
        #expect(adopted.title == "Renamed meanwhile" && adopted.tags == ["Plants", "to do"])
    }
}
