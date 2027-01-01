import Foundation
@testable import HearthDomain
import Testing

/// Reading the chats of a ChatGPT export: which messages of the tree are taken, how they are joined, named and
/// dated, and what is made of a file that is not an export. Every sample here is written by hand.
struct ChatGPTImportTests {
    private let subject = ChatGPTImport(pictureLabel: "[picture]")
    private let now = Date(timeIntervalSince1970: 2_000_000_000)

    /// One node of a chat's tree, as the export writes it.
    private static func node(
        _ id: String,
        parent: String?,
        children: [String] = [],
        message: String = "null"
    ) -> String {
        let parent = parent.map { "\"\($0)\"" } ?? "null"
        let children = children.map { "\"\($0)\"" }.joined(separator: ",")
        return "\"\(id)\": {\"id\": \"\(id)\", \"parent\": \(parent), \"children\": [\(children)], \"message\": \(message)}"
    }

    /// A message of plain text.
    private static func message(_ role: String, _ text: String, time: String = "null", kind: String = "text", isHidden: Bool = false) -> String {
        """
        {"id": "m", "author": {"role": "\(role)"}, "create_time": \(time),
         "content": {"content_type": "\(kind)", "parts": ["\(text)"]},
         "metadata": {"is_visually_hidden_from_conversation": \(isHidden), "model_slug": "gpt-4o"}}
        """
    }

    /// A whole chat of the given nodes.
    private static func chat(id: String = "c1", title: String = "\"Trip\"", times: String = "100.5, 300.25", current: String?, nodes: [String]) -> String {
        let parts = times.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let current = current.map { "\"current_node\": \"\($0)\"," } ?? ""
        return """
        {"title": \(title), "create_time": \(parts[0]), "update_time": \(parts[1]), "conversation_id": "\(id)", \(current)
         "mapping": {\(nodes.joined(separator: ","))}}
        """
    }

    private func read(_ chats: [String], held: Set<Conversation.ID> = []) throws -> ChatGPTImport.Result {
        try subject.result(from: Data("[\(chats.joined(separator: ","))]".utf8), held: held, now: now)
    }

    /// A question with two answers to it, the second of which was the one shown, and what followed that.
    private static let branched = chat(current: "a2b", nodes: [
        node("root", parent: nil, children: ["sys"]),
        node("sys", parent: "root", children: ["u1"], message: message("system", "Be kind.")),
        node("u1", parent: "sys", children: ["a1", "a2"], message: message("user", "Where to?", time: "110")),
        node("a1", parent: "u1", message: message("assistant", "Rome.", time: "120")),
        node("a2", parent: "u1", children: ["a2b"], message: message("assistant", "Lisbon.", time: "130")),
        node("a2b", parent: "a2", message: message("assistant", "Or Porto.", time: "140"))
    ])

    @Test func `the path to the current node is taken, other branches are left, and replies in a row are joined`() throws {
        let result = try read([Self.branched])

        let conversation = try #require(result.conversations.first)
        #expect(conversation.messages.map(\.role) == [.user, .assistant])
        #expect(conversation.messages.map(\.text) == ["Where to?", "Lisbon.\n\nOr Porto."])
        #expect(conversation.messages.map(\.createdAt) == [Date(timeIntervalSince1970: 110), Date(timeIntervalSince1970: 130)])
        #expect(conversation.title == "Trip")
        #expect(conversation.createdAt == Date(timeIntervalSince1970: 100.5))
        #expect(conversation.updatedAt == Date(timeIntervalSince1970: 300.25))
        #expect(conversation.modelID == nil)
        #expect(!conversation.isPrivate)
        #expect(result.unreadableCount == 0)
        #expect(!result.isCapped)
    }

    @Test func `with no current node the last child is followed down from the root`() throws {
        let nodes = [
            Self.node("root", parent: nil, children: ["u1"]),
            Self.node("u1", parent: "root", children: ["a1", "a2"], message: Self.message("user", "Hello")),
            Self.node("a1", parent: "u1", message: Self.message("assistant", "First")),
            Self.node("a2", parent: "u1", message: Self.message("assistant", "Second"))
        ]

        let result = try read([Self.chat(current: nil, nodes: nodes)])

        #expect(result.conversations.first?.messages.map(\.text) == ["Hello", "Second"])
    }

    @Test func `hidden, system, tool, code and reasoning messages are passed over`() throws {
        let nodes = [
            Self.node("root", parent: nil, children: ["h"]),
            Self.node("h", parent: "root", children: ["u"], message: Self.message("user", "My hidden profile", isHidden: true)),
            Self.node("u", parent: "h", children: ["t"], message: Self.message("user", "Add 2 and 2")),
            Self.node("t", parent: "u", children: ["c"], message: Self.message("tool", "4")),
            Self.node("c", parent: "t", children: ["th"], message: Self.message("assistant", "print(2 + 2)", kind: "code")),
            Self.node("th", parent: "c", children: ["a"], message: Self.message("assistant", "Thinking it over", kind: "thoughts")),
            Self.node("a", parent: "th", message: Self.message("assistant", "It is 4."))
        ]

        let result = try read([Self.chat(current: "a", nodes: nodes)])

        #expect(result.conversations.first?.messages.map(\.text) == ["Add 2 and 2", "It is 4."])
    }

    @Test func `a call the assistant made to a tool is not taken for something it said`() throws {
        let call = """
        {"author": {"role": "assistant"}, "recipient": "bio", "content": {"content_type": "text", "parts": ["User likes tea."]}}
        """
        let said = """
        {"author": {"role": "assistant"}, "recipient": "all", "content": {"content_type": "text", "parts": ["Noted."]}}
        """
        let nodes = [
            Self.node("u", parent: nil, children: ["c"], message: Self.message("user", "Remember I like tea")),
            Self.node("c", parent: "u", children: ["a"], message: call),
            Self.node("a", parent: "c", message: said)
        ]

        let result = try read([Self.chat(current: "a", nodes: nodes)])

        #expect(result.conversations.first?.messages.map(\.text) == ["Remember I like tea", "Noted."])
        #expect(result.conversations.first?.isImported == true)
    }

    @Test func `what was said in a voice chat is read as text, not counted as a picture`() throws {
        let sound = "{\"content_type\": \"audio_asset_pointer\", \"asset_pointer\": \"sediment://x\"}"
        let asked = "{\"content_type\": \"audio_transcription\", \"text\": \"How deep is the harbour?\", \"direction\": \"in\"}"
        let answered = "{\"content_type\": \"audio_transcription\", \"text\": \"About twelve metres.\", \"direction\": \"out\"}"
        let nodes = [
            Self.node("u", parent: nil, children: ["a"], message: Self.spoken("user", parts: [asked, sound])),
            Self.node("a", parent: "u", message: Self.spoken("assistant", parts: [answered, sound]))
        ]

        let result = try read([Self.chat(current: "a", nodes: nodes)])

        #expect(result.conversations.first?.messages.map(\.text) == ["How deep is the harbour?", "About twelve metres."])
    }

    /// A message of a voice chat, with the given parts.
    private static func spoken(_ role: String, parts: [String]) -> String {
        "{\"author\": {\"role\": \"\(role)\"}, \"content\": {\"content_type\": \"multimodal_text\", \"parts\": [\(parts.joined(separator: ","))]}}"
    }

    @Test func `text parts are joined by a blank line, and a message of pictures alone is named as one`() throws {
        let pointer = "{\"content_type\": \"image_asset_pointer\", \"asset_pointer\": \"file-service://x\"}"
        let parts = "[\(pointer), \"What is this?\", \"  \", \"And this?\"]"
        let mixed = "{\"author\": {\"role\": \"user\"}, \"content\": {\"content_type\": \"multimodal_text\", \"parts\": \(parts)}}"
        let pictureOnly = "{\"author\": {\"role\": \"user\"}, \"content\": {\"content_type\": \"multimodal_text\", \"parts\": [\(pointer)]}}"
        let nodes = [
            Self.node("u1", parent: nil, children: ["a1"], message: mixed),
            Self.node("a1", parent: "u1", children: ["u2"], message: Self.message("assistant", "A heron.")),
            Self.node("u2", parent: "a1", children: ["a2"], message: pictureOnly),
            Self.node("a2", parent: "u2", message: Self.message("assistant", "A crane."))
        ]

        let result = try read([Self.chat(current: "a2", nodes: nodes)])

        #expect(result.conversations.first?.messages.map(\.text) == ["What is this?\n\nAnd this?", "A heron.", "[picture]", "A crane."])
    }

    @Test func `a chat with no title and no times is named from its first message and dated from its messages, then from now`() throws {
        let dated = [
            Self.node("u", parent: nil, children: ["a"], message: Self.message("user", "How do tides work?", time: "500")),
            Self.node("a", parent: "u", message: Self.message("assistant", "The moon pulls.", time: "560"))
        ]
        let undated = [
            Self.node("u", parent: nil, children: ["a"], message: Self.message("user", "Hi")),
            Self.node("a", parent: "u", message: Self.message("assistant", "Hello"))
        ]

        let result = try read([
            Self.chat(id: "dated", title: "null", times: "null, null", current: "a", nodes: dated),
            Self.chat(id: "undated", title: "\"  \"", times: "null, null", current: "a", nodes: undated)
        ])

        let first = try #require(result.conversations.first)
        let second = try #require(result.conversations.last)
        #expect(first.title == "How do tides work?")
        #expect(first.createdAt == Date(timeIntervalSince1970: 500))
        #expect(first.updatedAt == Date(timeIntervalSince1970: 560))
        #expect(second.title == "Hi")
        #expect(second.createdAt == now)
        #expect(second.messages.map(\.createdAt) == [now, now])
    }

    @Test func `entries that are not chats, and chats with nothing the user wrote, are counted and the rest still read`() throws {
        let silent = Self.chat(id: "silent", current: "a", nodes: [Self.node("a", parent: nil, message: Self.message("assistant", "Anyone there?"))])

        let result = try read([Self.branched, "42", "{\"title\": \"No tree\"}", silent])

        #expect(result.conversations.count == 1)
        #expect(result.unreadableCount == 3)
    }

    @Test func `a file that is not an export is refused`() {
        for text in ["{\"title\": \"Trip\"}", "[]", "[1, 2, 3]", "not json at all", ""] {
            #expect(throws: ChatImportError.notAnExport) {
                try subject.result(from: Data(text.utf8))
            }
        }
    }

    @Test func `the same chat is given the same identifiers each time, and one already held is counted and left out`() throws {
        let first = try read([Self.branched])
        let again = try read([Self.branched, Self.branched])
        let id = try #require(first.conversations.first?.id)

        #expect(again.conversations.map(\.id) == [id])
        #expect(again.conversations.first?.messages.map(\.id) == first.conversations.first?.messages.map(\.id))
        #expect(again.alreadyHereCount == 1)

        let held = try read([Self.branched], held: [id])
        #expect(held.conversations.isEmpty)
        #expect(held.alreadyHereCount == 1)
    }

    @Test func `no more than the most chats are taken from one file, and a long message is cut`() throws {
        let long = String(repeating: "a", count: ChatGPTImport.maximumMessageLength + 10)
        let chats = (0...ChatGPTImport.maximumConversations).map { index in
            Self.chat(id: "c\(index)", current: "u", nodes: [Self.node("u", parent: nil, message: Self.message("user", index == 0 ? long : "Hi"))])
        }

        let result = try read(chats)

        #expect(result.conversations.count == ChatGPTImport.maximumConversations)
        #expect(result.isCapped)
        #expect(result.conversations.first?.messages.first?.text.count == ChatGPTImport.maximumMessageLength)
    }
}
