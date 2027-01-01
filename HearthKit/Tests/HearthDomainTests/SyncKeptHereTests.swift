import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// A project too large for the hub is kept on this device only: whatever the hub still holds of it, an older and
/// smaller version, never replaces or deletes the copy here.
@MainActor
struct SyncKeptHereTests {
    private static let beds = AttachedDocument(name: "beds.txt", text: "Four raised beds.")
    private static let soil = AttachedDocument(name: "soil.txt", text: "Sandy loam.")

    /// A device holding a project of two files that the hub refuses as too large, while the hub holds an older
    /// version of it with the first file alone.
    private func refused() async throws -> Refused {
        let hub = FakeHub()
        let device = SyncDevice(hub: hub)
        let project = Project.holding([Self.beds, Self.soil])
        hub.seed(.project(project.id), at: 5, body: SyncSamples.body(of: Project.holding([Self.beds]), files: [Self.beds]))
        hub.tooLargeIDs = [project.id.rawValue.uuidString.lowercased()]
        try await device.projects.save(project, adding: [Self.beds, Self.soil])
        #expect(try await device.syncNow() == 1)
        return Refused(hub: hub, device: device, project: project)
    }

    private struct Refused {
        let hub: FakeHub
        let device: SyncDevice
        let project: Project
    }

    @Test func `a project the hub refused keeps its files when another device changes the older copy the hub holds`() async throws {
        let refused = try await refused()
        let hub = refused.hub
        let device = refused.device
        let project = refused.project

        let smaller = SyncSamples.body(of: Project.holding([Self.beds], name: "Orchard"), files: [Self.beds])
        hub.seed(.project(project.id), at: 2_000_000, body: smaller)
        try await device.syncNow()

        let held = try #require(device.projects.project(for: project.id))
        #expect(held.name == "Garden")
        #expect(await device.projects.files(of: held) == [Self.beds, Self.soil])
        // Only the stamp of what was received is noted.
        #expect(device.sync.journal.seen[.project(project.id)] == SyncStamp(milliseconds: 2_000_000, writer: "other-device"))
    }

    @Test func `a project the hub refused is kept when another device deletes the copy the hub holds`() async throws {
        let refused = try await refused()
        let hub = refused.hub
        let device = refused.device
        let project = refused.project
        let chat = SyncSamples.conversation(title: "Tomatoes").updating(project: .project(project.id))
        try await device.conversations.save(chat)

        hub.seed(.project(project.id), at: 2_000_000, deleted: true, body: nil)
        try await device.syncNow()

        let held = try #require(device.projects.project(for: project.id))
        #expect(await device.projects.files(of: held) == [Self.beds, Self.soil])
        #expect(device.conversations.conversation(for: chat.id)?.projectID == project.id)
    }

    @Test func `that a project was refused is remembered after the app is opened again, until the hub takes it`() async throws {
        let refused = try await refused()
        let hub = refused.hub
        let device = refused.device
        let project = refused.project
        let key = SyncItemKey.project(project.id)

        await device.sync.flush()
        let saved = try JSONDecoder().decode(SyncJournal.self, from: try #require(device.journalFile.value))
        #expect(saved.keptHere == [key])
        let reopened = SyncStore(provider: SyncStoreProvider(
            loadSettings: { nil }, saveSettings: { _ in }, loadJournal: { [journal = device.journalFile] in journal.value }, saveJournal: { _ in },
            readToken: { nil }, writeToken: { _ in }
        ))
        // The version the hub refused is remembered too, so that the project is not built and sent again
        // at each launch: it is sent once it has changed.
        let stamp = try #require(device.sync.tooLarge[key])
        #expect(saved.refused == [key: stamp])
        #expect(reopened.tooLarge == [key: stamp])
        #expect(reopened.isKeptHere(key))
        let putsBefore = hub.puts.count
        #expect(try await device.syncNow() == 1)
        #expect(hub.puts.count == putsBefore)

        hub.tooLargeIDs = []
        let held = try #require(device.projects.project(for: project.id))
        try await device.projects.save(held.updating(name: "Orchard"))
        #expect(try await device.syncNow() == 0)
        #expect(!device.sync.isKeptHere(key))
        #expect(device.sync.journal.keptHere == nil)
        #expect(device.sync.journal.refused == nil)
    }

    @Test func `which version a hub refused is forgotten with the hub, while the project stays kept here, and goes when it is deleted`() async throws {
        let refused = try await refused()
        let device = refused.device
        let key = SyncItemKey.project(refused.project.id)
        #expect(device.sync.tooLarge[key] != nil)

        // Another hub is asked afresh, and until it takes the project the copy here is still not replaced.
        device.sync.update(SyncSettings(hubAddress: "https://other.example", isEnabled: true))
        #expect(device.sync.tooLarge.isEmpty && device.sync.journal.refused == nil)
        #expect(device.sync.isKeptHere(key))

        device.sync.markTooLarge(key, at: SyncStamp(milliseconds: 7, writer: "here"))
        try await device.projects.delete(refused.project.id)
        #expect(device.sync.tooLarge.isEmpty && !device.sync.isKeptHere(key))

        device.sync.markTooLarge(key, at: SyncStamp(milliseconds: 7, writer: "here"))
        await device.sync.reset()
        #expect(device.sync.tooLarge.isEmpty && !device.sync.isKeptHere(key))
    }

    @Test func `a project plainly over what the hub takes is not read to be sent, is marked as kept here, and is not replaced`() async throws {
        let hub = FakeHub()
        let device = SyncDevice(hub: hub)
        // Records that say how long their texts are: five books of four and a half million characters. No text
        // is kept for them, so reading them to send would find nothing, and the project would not be counted.
        let books = (1...5).map { number in
            ProjectDocument(
                id: AttachedDocument.ID(UUID()), name: "book \(number).txt", characterCount: 4_500_000, wordCount: 800_000, pageCount: nil, fingerprint: 1
            )
        }
        let project = Project(name: "Library", documents: books)
        try await device.projects.save(project)
        // Another device changed the smaller copy the hub holds, later than this one was saved here.
        hub.seed(.project(project.id), at: 2_000_000, body: SyncSamples.body(of: Project.holding([Self.beds]), files: [Self.beds]))

        #expect(try await device.syncNow() == 1)

        #expect(hub.puts.isEmpty)
        #expect(device.sync.isKeptHere(.project(project.id)))
        #expect(device.projects.project(for: project.id)?.documents == books)
    }
}
