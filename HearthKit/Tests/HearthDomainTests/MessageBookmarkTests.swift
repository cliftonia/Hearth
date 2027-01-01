import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// A bookmark on a message: set and taken away, kept on disk and through sync, and staying with its message as
/// replies are asked for again and versions of the chat are set aside.
struct MessageBookmarkTests {
    /// A wire example of the shared `Spec` folder, as far as this needs it.
    private struct WireFile: Decodable {
        let id: String
        let put: JSONValue
    }

    private static let asked = WireTime.date(milliseconds: 1_794_821_412_000)
    private static let marked = WireTime.date(milliseconds: 1_794_821_500_250)

    private static let question = Message(role: .user, text: "Tomatoes?", createdAt: asked)
    private static let reply = Message(role: .assistant, text: "In spring.", createdAt: asked.addingTimeInterval(1))

    @Test func `a message is bookmarked at a moment, and is as it was once the bookmark is taken away`() {
        let bookmarked = Self.question.bookmarked(at: Self.marked)

        #expect(!Self.question.isBookmarked)
        #expect(bookmarked.isBookmarked && bookmarked.bookmarkedAt == Self.marked)
        #expect(bookmarked.id == Self.question.id && bookmarked.text == Self.question.text)
        #expect(bookmarked.bookmarked(at: nil) == Self.question)
    }

    @Test func `a bookmark is kept on disk, and a message saved before bookmarks reads as having none`() throws {
        let bookmarked = Self.question.bookmarked(at: Self.marked)

        let saved = try JSONEncoder().encode(bookmarked)
        let plain = try #require(String(data: try JSONEncoder().encode(Self.question), encoding: .utf8))

        #expect(try JSONDecoder().decode(Message.self, from: saved) == bookmarked)
        #expect(!plain.contains("bookmarkedAt"))
        #expect(try !JSONDecoder().decode(Message.self, from: Data(plain.utf8)).isBookmarked)
    }

    @Test func `a bookmark goes to the wire and back, in the thread and in a set-aside version, and is left out where there is none`() throws {
        let branch = MessageBranch(parentID: nil, messages: [Message(role: .user, text: "Basil?", createdAt: Self.asked).bookmarked(at: Self.marked)])
        let chat = Conversation(title: "Garden", messages: [Self.question, Self.reply.bookmarked(at: Self.marked)], branches: [branch], createdAt: Self.asked)

        let body = try chat.syncBody()
        let back = try Conversation(from: try SyncWire.decode(ConversationBodyDTO.self, from: body), id: chat.id, modifiedAt: chat.modifiedAt)

        let written = body.objectValue?["messages"]?.arrayValue?.map { $0.objectValue ?? [:] } ?? []
        #expect(written.first?.keys.contains("bookmarkedAt") == false)
        #expect(written.last?["bookmarkedAt"] == .string("2026-11-16T09:31:40.250Z"))
        #expect(back.messages == chat.messages)
        #expect(back.branches == [branch])
    }

    @Test func `the wire example's bookmark is read into its reply, and no other message has one`() throws {
        let file = try Spec.load(WireFile.self, "wire/conversation.json")
        let body = try #require(file.put.objectValue?["body"])

        let conversation = try Conversation(
            from: try SyncWire.decode(ConversationBodyDTO.self, from: body),
            id: Conversation.ID(try #require(UUID(uuidString: file.id))),
            modifiedAt: Date()
        )

        #expect(conversation.messages.map(\.isBookmarked) == [false, true])
        #expect(conversation.messages.last?.bookmarkedAt == WireTime.date(milliseconds: 1_794_776_790_000))
        #expect(conversation.branches.flatMap(\.messages).allSatisfy { !$0.isBookmarked })
    }

    @Test func `a reply keeps its bookmark when it is asked for again, and whichever of its attempts is shown`() throws {
        let bookmarked = Self.reply.bookmarked(at: Self.marked)

        let again = bookmarked.startingNewVersion().updating(text: "After the last frost.")

        #expect(again.bookmarkedAt == Self.marked)
        #expect(again.showingVersion(0).bookmarkedAt == Self.marked)
        #expect(try #require(again.droppingShownVersion()).bookmarkedAt == Self.marked)
        #expect(!Self.reply.startingNewVersion().isBookmarked)
    }

    @Test func `a bookmark goes with its message into a version set aside, and comes back with it`() {
        let chat = Conversation(title: "Garden", messages: [Self.question.bookmarked(at: Self.marked), Self.reply])

        let cut = ThreadVersions.settingAside(from: Self.question.id, in: chat)
        let edited = cut.updating(messages: [Message(role: .user, text: "Basil?", createdAt: Self.asked.addingTimeInterval(60))])
        let back = ThreadVersions.switching(at: edited.messages[0].id, by: -1, in: edited)

        #expect(edited.messages.allSatisfy { !$0.isBookmarked })
        #expect(edited.branches.first?.messages.first?.bookmarkedAt == Self.marked)
        #expect(back.messages == chat.messages)
        #expect(back.branches.flatMap(\.messages).allSatisfy { !$0.isBookmarked })
    }
}
