import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// The versions of a reply remember the model that wrote each, and a comparison opens on the right two of them.
struct ReplyComparisonTests {
    private static let gemma = ChatModel.ID("gemma4:latest")
    private static let qwen = ChatModel.ID("library/qwen3:cloud")
    private static let when = WireTime.date(milliseconds: 1_794_821_412_345)

    /// A reply by one model with an earlier attempt by another, the later one shown.
    private static let reply = Message(
        role: .assistant, text: "Second.", otherVersions: [ReplyVersion(text: "First.", modelID: gemma)], versionIndex: 1,
        modelID: qwen, createdAt: when
    )

    @Test(arguments: [(0, 2, 0, 1), (1, 2, 0, 1), (2, 3, 1, 2), (0, 3, 0, 1), (4, 5, 3, 4), (9, 2, 0, 1)])
    func `a comparison opens on the shown version and the one before it`(shown: Int, count: Int, leading: Int, trailing: Int) {
        let pair = ReplyComparison.openingPair(versionIndex: shown, count: count)

        #expect(pair?.leading == leading)
        #expect(pair?.trailing == trailing)
    }

    @Test func `a reply with one version has nothing to compare`() {
        #expect(ReplyComparison.openingPair(versionIndex: 0, count: 1) == nil)
        #expect(ReplyComparison.openingPair(versionIndex: 0, count: 0) == nil)
    }

    @Test func `a side steps through the versions and stops at either end`() {
        #expect(ReplyComparison.stepped(from: 1, by: 1, count: 3) == 2)
        #expect(ReplyComparison.stepped(from: 2, by: 1, count: 3) == 2)
        #expect(ReplyComparison.stepped(from: 0, by: -1, count: 3) == 0)
    }

    @Test func `each version keeps its model as another is shown, asked for again or given up`() throws {
        let reply = Self.reply

        #expect(reply.allVersions.map(\.modelID) == [Self.gemma, Self.qwen])
        let first = reply.showingVersion(0)
        #expect((first.text, first.modelID) == ("First.", Self.gemma))
        #expect(first.allVersions == reply.allVersions)

        let third = first.startingNewVersion(writtenBy: Self.qwen)
        #expect((third.versionIndex, third.modelID) == (2, Self.qwen))
        #expect(third.otherVersions.map(\.modelID) == [Self.gemma, Self.qwen])
        // An attempt that came to nothing leaves the latest of the others shown, by the model that wrote it.
        let left = try #require(third.droppingShownVersion())
        #expect((left.text, left.modelID, left.versionCount) == ("Second.", Self.qwen, 2))
    }

    @Test func `the model is named only where the versions are not all by one`() {
        let alone = Message(role: .assistant, text: "Only.", modelID: Self.gemma)
        let same = Message(role: .assistant, text: "b", otherVersions: [ReplyVersion(text: "a", modelID: Self.gemma)], versionIndex: 1, modelID: Self.gemma)
        let older = Message(role: .assistant, text: "b", otherVersions: [ReplyVersion(text: "a")], versionIndex: 1, modelID: Self.gemma)

        #expect(ReplyComparison.shownModelName(of: alone) == nil)
        #expect(ReplyComparison.shownModelName(of: same) == nil)
        #expect(ReplyComparison.shownModelName(of: Self.reply) == "qwen3")
        #expect(ReplyComparison.shownModelName(of: Self.reply.showingVersion(0)) == "gemma4")
        // A version written before the model was kept is not known to be by the same one, and has no name itself.
        #expect(ReplyComparison.shownModelName(of: older) == "gemma4")
        #expect(ReplyComparison.shownModelName(of: older.showingVersion(0)) == nil)
    }

    @Test func `a saved reply keeps the model of every version, and one saved before models were kept still reads`() throws {
        let saved = try JSONDecoder().decode(Message.self, from: try JSONEncoder().encode(Self.reply))
        #expect(saved == Self.reply)

        let old = """
        {"id":"\(UUID().uuidString)","role":"assistant","text":"Second.","createdAt":0,
         "otherVersions":[{"text":"First.","thinking":"","sources":[]}],"versionIndex":1}
        """
        let read = try JSONDecoder().decode(Message.self, from: Data(old.utf8))
        #expect(read.modelID == nil)
        #expect(read.allVersions.map(\.modelID) == [nil, nil])
        #expect(read.allVersions.map(\.text) == ["First.", "Second."])
    }

    @Test func `the model of every version goes to the wire as modelId and back`() throws {
        let dto = MessageDTO(from: Self.reply)
        let json = try SyncWire.json(from: dto).objectValue ?? [:]

        #expect(json["modelId"]?.stringValue == "library/qwen3:cloud")
        #expect(json["otherVersions"]?.arrayValue?.first?.objectValue?["modelId"]?.stringValue == "gemma4:latest")
        let back = try Message(from: try SyncWire.decode(MessageDTO.self, from: try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(json))))
        #expect(back == Self.reply)
    }

    @Test func `a message from the wire without models reads with none, and writes none back`() throws {
        let json: JSONValue = .object([
            "id": .string(Self.reply.id.rawValue.uuidString.lowercased()), "role": .string("assistant"), "text": .string("Second."),
            "createdAt": .string("2026-11-16T09:30:12Z"), "versionIndex": .integer(1),
            "otherVersions": .array([.object(["text": .string("First.")])])
        ])

        let message = try Message(from: try SyncWire.decode(MessageDTO.self, from: json))

        #expect(message.allVersions.map(\.modelID) == [nil, nil])
        let written = try SyncWire.json(from: MessageDTO(from: message)).objectValue ?? [:]
        #expect(written["modelId"] == nil)
        #expect(written["otherVersions"]?.arrayValue?.first?.objectValue?["modelId"] == nil)
    }
}
