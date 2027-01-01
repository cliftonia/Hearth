import Foundation
@testable import HearthDomain
import Testing

/// Setting aside what followed an edited message, numbering the versions at one point, and stepping between them.
struct ThreadVersionsTests {
    /// A message written at the given second, so that the order of the versions is known.
    private static func message(_ text: String, at second: Double, role: MessageRole = .user) -> Message {
        Message(role: role, text: text, createdAt: Date(timeIntervalSince1970: second))
    }

    /// A question and its reply, written at the given second and the one after.
    private static func turn(_ text: String, at second: Double) -> [Message] {
        [message(text, at: second), message("Re: \(text)", at: second + 1, role: .assistant)]
    }

    /// The chat as it stands once the message at the given place has been edited into the given turn.
    private static func editing(_ conversation: Conversation, at index: Int, into text: String, at second: Double) -> Conversation {
        let cut = ThreadVersions.settingAside(from: conversation.messages[index].id, in: conversation)
        return cut.updating(messages: cut.messages + turn(text, at: second))
    }

    private static func texts(_ conversation: Conversation) -> [String] {
        conversation.messages.map(\.text)
    }

    /// Every message of the chat, on screen or set aside.
    private static func everyID(in conversation: Conversation) -> [Message.ID] {
        (conversation.messages + conversation.branches.flatMap(\.messages)).map(\.id)
    }

    /// Whether no message is held twice, no branch is empty, and every branch hangs from a message still held.
    private static func isSound(_ conversation: Conversation) -> Bool {
        let ids = everyID(in: conversation)
        let known = Set(ids)
        return known.count == ids.count
            && conversation.branches.allSatisfy { !$0.messages.isEmpty && ($0.parentID.map(known.contains) ?? true) }
    }

    @Test func `setting a message aside keeps it and what followed as a branch after the message before it`() throws {
        let chat = Conversation(messages: Self.turn("One", at: 1) + Self.turn("Two", at: 3))

        let cut = ThreadVersions.settingAside(from: chat.messages[2].id, in: chat)

        #expect(cut.messages == Array(chat.messages[..<2]))
        let branch = try #require(cut.branches.first)
        #expect(cut.branches.count == 1)
        #expect(branch.parentID == chat.messages[1].id)
        #expect(branch.messages == Array(chat.messages[2...]))
        #expect(ThreadVersions.settingAside(from: Message.ID(UUID()), in: chat) == chat)
    }

    @Test func `a message with no other version is the first of one`() {
        let chat = Conversation(messages: Self.turn("One", at: 1))

        let place = ThreadVersions.versions(of: chat.messages[0].id, in: chat)

        #expect(place?.index == 0)
        #expect(place?.count == 1)
        #expect(ThreadVersions.versions(of: Message.ID(UUID()), in: chat) == nil)
    }

    @Test func `the versions keep their numbers whichever of them is on screen`() {
        var chat = Conversation(messages: Self.turn("One", at: 1) + Self.turn("A", at: 3))
        chat = Self.editing(chat, at: 2, into: "B", at: 10)
        chat = Self.editing(chat, at: 2, into: "C", at: 20)
        let whole = Set(Self.everyID(in: chat))

        var seen: [String] = []
        for offset in [0, -1, -1, 2, -1, 1] {
            chat = ThreadVersions.switching(at: chat.messages[2].id, by: offset, in: chat)
            let place = ThreadVersions.versions(of: chat.messages[2].id, in: chat)
            seen.append("\(chat.messages[2].text) \((place?.index ?? -1) + 1)/\(place?.count ?? 0)")
            #expect(Self.isSound(chat))
            #expect(Set(Self.everyID(in: chat)) == whole)
        }

        #expect(seen == ["C 3/3", "B 2/3", "A 1/3", "C 3/3", "B 2/3", "C 3/3"])
        #expect(Self.texts(chat) == ["One", "Re: One", "C", "Re: C"])
    }

    @Test func `stepping past either end, or from a message not on screen, changes nothing`() {
        let chat = Self.editing(Conversation(messages: Self.turn("A", at: 1)), at: 0, into: "B", at: 10)
        let shown = chat.messages[0].id

        #expect(ThreadVersions.switching(at: shown, by: 1, in: chat) == chat)
        #expect(ThreadVersions.switching(at: shown, by: -2, in: chat) == chat)
        #expect(ThreadVersions.switching(at: chat.branches[0].messages[0].id, by: 1, in: chat) == chat)
    }

    @Test func `versions of the first message hang from nothing, and those inside a set-aside version return with it`() throws {
        let first = Conversation(messages: Self.turn("One", at: 1) + Self.turn("Two", at: 3))
        var chat = Self.editing(first, at: 2, into: "Two again", at: 10)
        chat = Self.editing(chat, at: 0, into: "One again", at: 20)

        #expect(chat.branches.map(\.parentID).contains(nil))
        #expect(Self.texts(chat) == ["One again", "Re: One again"])
        #expect(ThreadVersions.versions(of: chat.messages[0].id, in: chat)?.index == 1)

        chat = ThreadVersions.switching(at: chat.messages[0].id, by: -1, in: chat)
        #expect(Self.texts(chat) == ["One", "Re: One", "Two again", "Re: Two again"])
        let inner = try #require(ThreadVersions.versions(of: chat.messages[2].id, in: chat))
        #expect(inner.index == 1)
        #expect(inner.count == 2)

        chat = ThreadVersions.switching(at: chat.messages[2].id, by: -1, in: chat)
        #expect(chat.messages == first.messages)
        #expect(Self.isSound(chat))

        // There and back again leaves the same versions in the same places.
        chat = ThreadVersions.switching(at: chat.messages[0].id, by: 1, in: chat)
        chat = ThreadVersions.switching(at: chat.messages[0].id, by: -1, in: chat)
        #expect(chat.messages == first.messages)
        #expect(ThreadVersions.versions(of: chat.messages[2].id, in: chat)?.count == 2)
    }

    @Test func `an eleventh version drops the oldest one set aside, and the branches that hung inside it`() {
        // The first version holds a version of its own, at its second question.
        var chat = Self.editing(Conversation(messages: Self.turn("First", at: 1) + Self.turn("Inner", at: 3)), at: 2, into: "Inner again", at: 5)
        for number in 2...10 {
            chat = Self.editing(chat, at: 0, into: "Version \(number)", at: Double(number * 10))
        }
        #expect(ThreadVersions.versions(of: chat.messages[0].id, in: chat)?.count == ThreadVersions.maximumCount)
        #expect(chat.branches.count == 10)

        chat = Self.editing(chat, at: 0, into: "Version 11", at: 200)

        let place = ThreadVersions.versions(of: chat.messages[0].id, in: chat)
        #expect(place?.index == 9)
        #expect(place?.count == ThreadVersions.maximumCount)
        let kept = chat.branches.flatMap(\.messages).map(\.text)
        #expect(!kept.contains("First"))
        #expect(!kept.contains("Inner"))
        #expect(!kept.contains("Inner again"))
        #expect(kept.contains("Version 2"))
        #expect(chat.branches.count == 9)
        #expect(Self.isSound(chat))
    }

    @Test func `versions set aside with photos are dropped, oldest first, once together they are over the budget`() {
        // Three megabytes of picture in every question, so that three versions set aside are over eight.
        let photo = Data(count: 3 * 1024 * 1024)
        func pictured(_ text: String, at second: Double) -> [Message] {
            [Message(role: .user, text: text, imagesJPEG: [photo], createdAt: Date(timeIntervalSince1970: second))]
                + [Self.message("Re: \(text)", at: second + 1, role: .assistant)]
        }
        var chat = Conversation(messages: pictured("Version 1", at: 1))
        for number in 2...4 {
            let cut = ThreadVersions.settingAside(from: chat.messages[0].id, in: chat)
            chat = cut.updating(messages: cut.messages + pictured("Version \(number)", at: Double(number * 10)))
        }

        #expect(chat.branches.map { $0.messages[0].text } == ["Version 2", "Version 3"])
        #expect(ThreadVersions.attachmentBytes(in: chat.branches) <= ThreadVersions.maximumAttachmentBytes)
        #expect(chat.messages[0].text == "Version 4" && Self.isSound(chat))
    }

    @Test func `the version just left is kept even when it is the oldest`() {
        var chat = Conversation(messages: Self.turn("Version 1", at: 1))
        for number in 2...10 {
            chat = Self.editing(chat, at: 0, into: "Version \(number)", at: Double(number * 10))
        }
        chat = ThreadVersions.switching(at: chat.messages[0].id, by: -9, in: chat)
        #expect(chat.messages[0].text == "Version 1")

        chat = Self.editing(chat, at: 0, into: "Version 11", at: 200)

        let kept = chat.branches.map { $0.messages[0].text }
        #expect(kept.contains("Version 1"))
        #expect(!kept.contains("Version 2"))
        #expect(ThreadVersions.versions(of: chat.messages[0].id, in: chat)?.count == ThreadVersions.maximumCount)
    }
}
