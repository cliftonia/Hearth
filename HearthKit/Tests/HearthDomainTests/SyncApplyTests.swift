import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// What happens to a received item when the copy here changes while the received one is being read.
@MainActor
struct SyncApplyTests {
    @Test func `a chat that begins a reply while a received copy is being read is not replaced until it is finished`() async throws {
        let hub = FakeHub()
        let device = SyncDevice(hub: hub)
        let chat = SyncSamples.conversation(title: "Open")
        try await device.conversations.save(chat)
        try await device.syncNow()
        hub.seed(.conversation(chat.id), at: 9_000_000, body: SyncSamples.body(of: chat.updating(title: "Renamed elsewhere")))
        // Sync asks after the chat as it plans the page and again as the chat's turn comes. The reply begins after
        // both, by the time it asks a third time: while the received copy is being read.
        var looks = 0
        device.beforeBusyCheck = { [unowned device] in
            looks += 1
            if looks == 3 {
                device.busy = [chat.id]
            }
        }

        try await device.syncNow()
        #expect(device.conversations.conversation(for: chat.id)?.title == "Open")
        #expect(device.sync.journal.cursor < hub.latestSeq)

        device.beforeBusyCheck = nil
        device.busy = []
        try await device.syncNow()
        #expect(device.conversations.conversation(for: chat.id)?.title == "Renamed elsewhere")
        #expect(device.sync.journal.cursor == hub.latestSeq)
    }
}
