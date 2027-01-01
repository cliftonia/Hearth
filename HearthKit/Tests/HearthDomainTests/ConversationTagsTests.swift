import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// The tags a chat carries: how the store adds and removes them, how they are kept on disk and through sync, and
/// how a search finds a chat by one.
@MainActor
struct ConversationTagsTests {
    /// The store under test, with what it wrote to disk and what it told sync.
    struct Fixture {
        let subject: ConversationStore
        let saved: Recorder<Conversation>
        let told: Recorder<SyncLocalChangeKind>
    }

    private static let moment = Date(timeIntervalSince1970: 1_800_000_000)

    private let garden = Conversation(title: "Garden", tags: ["Plants"], createdAt: Self.day(1), updatedAt: Self.day(1))
    private let boat = Conversation(title: "Boat", createdAt: Self.day(2), updatedAt: Self.day(2))
    private let secret = Conversation(title: "Secret", isPrivate: true, createdAt: Self.day(3), updatedAt: Self.day(3))

    /// A moment long before `moment`, later for a higher number.
    private static func day(_ number: Double) -> Date {
        Date(timeIntervalSince1970: number * 86_400)
    }

    /// A chat last active at `moment`, so that nothing but the words decides the order a search lists it in.
    private func chat(_ title: String, _ text: String = "", tags: [String] = []) -> Conversation {
        let messages = text.isEmpty ? [] : [Message(role: .user, text: text)]
        return Conversation(title: title, messages: messages, tags: tags, createdAt: Self.moment, updatedAt: Self.moment)
    }

    /// A store whose disk already holds the three chats, loaded.
    private func makeTestSubject() async throws -> Fixture {
        let saved = Recorder<Conversation>()
        let told = Recorder<SyncLocalChangeKind>()
        let stored = [garden, boat, secret]
        let provider = ConversationDataProvider(loadAll: { stored }, save: { saved.record($0) }, delete: { _ in }, deleteAll: {})
        let subject = ConversationStore(provider: provider) { Self.moment }
        subject.onLocalChange = { told.record($0) }
        try await subject.load()
        return Fixture(subject: subject, saved: saved, told: told)
    }

    // MARK: The store

    @Test func `a tag is added to a chat and taken from it, and the tags in use are counted`() async throws {
        let fixture = try await makeTestSubject()

        try await fixture.subject.addTags("  #Work ", to: boat.id)
        try await fixture.subject.addTags("boats, work", to: boat.id)

        #expect(fixture.subject.conversation(for: boat.id)?.tags == ["Work", "boats"])
        #expect(fixture.subject.tags == [TagCount(name: "boats", count: 1), TagCount(name: "Plants", count: 1), TagCount(name: "Work", count: 1)])

        try await fixture.subject.removeTag("WORK", from: boat.id)

        #expect(fixture.subject.conversation(for: boat.id)?.tags == ["boats"])
        #expect(fixture.subject.tags.map(\.name) == ["boats", "Plants"])
        #expect(fixture.saved.values.map(\.tags) == [["Work"], ["Work", "boats"], ["boats"]])
    }

    @Test func `a tag another chat carries is added as that chat spells it`() async throws {
        let fixture = try await makeTestSubject()

        try await fixture.subject.addTags("PLANTS", to: boat.id)

        #expect(fixture.subject.conversation(for: boat.id)?.tags == ["Plants"])
        #expect(fixture.subject.tags == [TagCount(name: "Plants", count: 2)])
    }

    @Test func `a chat takes no more than eight tags, and a private chat none`() async throws {
        let fixture = try await makeTestSubject()

        try await fixture.subject.addTags("a,b,c,d,e,f,g,h,i", to: boat.id)
        try await fixture.subject.addTags("j", to: boat.id)
        try await fixture.subject.addTags("hidden", to: secret.id)

        #expect(fixture.subject.conversation(for: boat.id)?.tags == ["a", "b", "c", "d", "e", "f", "g", "h"])
        #expect(fixture.subject.conversation(for: secret.id)?.tags.isEmpty == true)
        // Typing that adds nothing writes nothing.
        #expect(fixture.saved.values.count == 1)
    }

    @Test func `tagging counts as a change for sync, as a rename does, and leaves the chat's place in the list alone`() async throws {
        let fixture = try await makeTestSubject()
        let before = try #require(fixture.subject.conversation(for: garden.id))

        try await fixture.subject.addTags("herbs", to: garden.id)

        let after = try #require(fixture.subject.conversation(for: garden.id))
        #expect(after.modifiedAt == SyncClock.flooredToMillisecond(Self.moment) && after.modifiedAt > before.modifiedAt)
        #expect(after.updatedAt == before.updatedAt)
        #expect(fixture.subject.conversations.map(\.title) == ["Secret", "Boat", "Garden"])
        #expect(fixture.told.values == [.changed(.conversation(garden.id))])

        try await fixture.subject.removeTag("herbs", from: garden.id)
        try await fixture.subject.removeTag("herbs", from: garden.id)

        #expect(fixture.told.values.count == 2)
        #expect(try #require(fixture.subject.conversation(for: garden.id)).modifiedAt > after.modifiedAt)
    }

    @Test func `a copy of the chat made before it was tagged does not undo the tags, nor does setting a version aside`() async throws {
        let fixture = try await makeTestSubject()
        try await fixture.subject.addTags("work", to: boat.id)
        let asked = Message(role: .user, text: "Paint the hull?")
        let branch = MessageBranch(parentID: nil, messages: [Message(role: .user, text: "Varnish the deck?")])

        // The open chat's own copy knows nothing of the tag; it saves a reply, and then an edit that sets a version aside.
        try await fixture.subject.save(boat.updating(messages: [asked]))
        try await fixture.subject.save(boat.updating(messages: [asked], branches: [branch]))

        let kept = try #require(fixture.subject.conversation(for: boat.id))
        #expect(kept.tags == ["work"])
        #expect(kept.branches == [branch])
        #expect(kept.updating(title: "Renamed", isPinned: true).withPersona(nil).tags == ["work"])
    }

    @Test func `the tags in use are counted once for the chats as they stand, and again only when a chat changes`() async throws {
        let fixture = try await makeTestSubject()

        _ = fixture.subject.tags
        _ = fixture.subject.tags
        #expect(fixture.subject.tags == [TagCount(name: "Plants", count: 1)])
        #expect(fixture.subject.tagCountings == 1)

        try await fixture.subject.addTags("work", to: boat.id)
        #expect(fixture.subject.tags.map(\.name) == ["Plants", "work"])
        _ = fixture.subject.tags
        // The list changed twice at most for the one save; asking again does not count again.
        let counted = fixture.subject.tagCountings
        _ = fixture.subject.tags
        #expect(fixture.subject.tagCountings == counted && counted <= 3)

        try await fixture.subject.deleteRemote(garden.id)
        #expect(fixture.subject.tags == [TagCount(name: "work", count: 1)])
    }

    // MARK: On disk and on the wire

    @Test func `tags are kept on disk in their order, and left out of a chat that has none`() throws {
        let tagged = Conversation(title: "Garden", tags: ["Plants", "to do"])

        let saved = try JSONEncoder().encode(tagged)
        let plain = try #require(String(data: try JSONEncoder().encode(Conversation(title: "Boat")), encoding: .utf8))

        #expect(try JSONDecoder().decode(Conversation.self, from: saved).tags == ["Plants", "to do"])
        #expect(!plain.contains("tags"))
        #expect(try JSONDecoder().decode(Conversation.self, from: Data(plain.utf8)).tags.isEmpty)
    }

    @Test func `tags go to the wire and back, and are left out of the body of a chat that has none`() throws {
        let tagged = Conversation(title: "Garden", tags: ["Plants", "to do"], createdAt: Self.moment, updatedAt: Self.moment)

        let body = try tagged.syncBody()
        let back = try Conversation(from: try SyncWire.decode(ConversationBodyDTO.self, from: body), id: tagged.id, modifiedAt: tagged.modifiedAt)

        #expect(body.objectValue?["tags"] == .array([.string("Plants"), .string("to do")]))
        #expect(back == tagged)
        #expect(try Conversation(title: "Boat").syncBody().objectValue?.keys.contains("tags") == false)
    }

    @Test func `tags from another device are made to the rule as they are read`() throws {
        let body = try Conversation(title: "Garden", createdAt: Self.moment, updatedAt: Self.moment).syncBody()
        var members = try #require(body.objectValue)
        members["tags"] = .array([.string(" #Plants "), .string("plants"), .string(""), .string("a,b")])

        let read = try Conversation(from: try SyncWire.decode(ConversationBodyDTO.self, from: .object(members)), id: garden.id, modifiedAt: Self.moment)

        #expect(read.tags == ["Plants", "a", "b"])
    }

    @Test func `a build that does not know tags carries them back to the hub, and one that does reads them out of what was kept`() throws {
        let tagged = try Conversation(title: "Garden", tags: ["Plants"], createdAt: Self.moment, updatedAt: Self.moment).syncBody()
        let untagged = try Conversation(title: "Garden renamed", createdAt: Self.moment, updatedAt: Self.moment).syncBody()
        let knownBefore = SyncWire.conversationFields.subtracting(["tags"])

        // The older build keeps the field it does not know, and puts it back into the body it writes.
        let kept = SyncUnknownFieldsDTO(from: tagged, known: knownBefore)
        let sent = kept.merged(into: untagged)

        #expect(kept.body == ["tags": .array([.string("Plants")])])
        #expect(sent.objectValue?["tags"] == .array([.string("Plants")]))
        #expect(sent.objectValue?["title"] == .string("Garden renamed"))
        // Updated, the app finds a field it now knows among those kept, which is what has it read them into the chat.
        #expect(kept.holdsKnownFields(known: SyncWire.conversationFields))
        #expect(try SyncWire.decode(ConversationBodyDTO.self, from: sent).tags == ["Plants"])
        #expect(SyncUnknownFieldsDTO(from: tagged, known: SyncWire.conversationFields).isEmpty)
    }

    // MARK: Searching

    @Test func `a chat is found by the beginning of one of its tags, below a title that matches and above a message`() {
        let titled = chat("Recipes for winter")
        let tagged = chat("Sunday", "Soup?", tags: ["quick", "Recipes"])
        let said = chat("Monday", "Any recipes for leeks?")
        let index = ChatSearchIndex(conversations: [said, tagged, titled, boat])

        let found = index.results(for: "rec")

        #expect(found.map(\.conversationID) == [titled.id, tagged.id, said.id])
        #expect(found.map(\.tag) == [nil, "Recipes", nil])
        #expect(found[1].match == nil)
        #expect(index.results(for: "RECIPES").map(\.tag) == [nil, "Recipes", nil])
    }

    @Test func `a tag is found by its first letter too, and by a symbol it begins with, where no word is found`() {
        let tagged = chat("Sunday", "Soup?", tags: ["quick", "@home"])
        let index = ChatSearchIndex(conversations: [tagged, boat])

        #expect(index.results(for: "q") == [ChatSearchResult(conversationID: tagged.id, match: nil, tag: "quick")])
        #expect(index.results(for: "@h").map(\.tag) == ["@home"])
        #expect(index.results(for: "uick").isEmpty)
    }

    @Test func `a chat found by a tag and in a message is given with both, so that the message can be shown and jumped to`() throws {
        let both = chat("Sunday", "Three recipes for soup.", tags: ["Recipes"])
        let index = ChatSearchIndex(conversations: [both, boat])

        let ranked = try #require(index.results(for: "recipes").first)
        #expect(ranked.tag == "Recipes")
        #expect(ranked.match?.messageID == both.messages[0].id)

        // Part of a word finds nothing by words, and the chat is then found as typed: its message first.
        let symbols = chat("Monday", "Is @home the right tag?", tags: ["@home"])
        let typed = try #require(ChatSearchIndex(conversations: [symbols]).results(for: "@ho").first)
        #expect(typed.tag == "@home")
        #expect(typed.match?.messageID == symbols.messages[0].id)
    }

    @Test func `a search told a tag finds only that tag's chats, in whatever case the tag is given, among all that were read`() {
        let tagged = chat("Sunday", "Leek soup.", tags: ["Recipes"])
        let plain = chat("Monday", "Leek pie.")
        let index = ChatSearchIndex(conversations: [tagged, plain])

        #expect(index.results(for: "leek").count == 2)
        #expect(index.results(for: "leek", in: ChatSearchScope(tag: "RECIPES")).map(\.conversationID) == [tagged.id])
        #expect(index.results(for: "ee", in: ChatSearchScope(tag: "recipes")).map(\.conversationID) == [tagged.id])
        #expect(index.results(for: "leek", in: ChatSearchScope(tag: "other")).isEmpty)
    }
}
