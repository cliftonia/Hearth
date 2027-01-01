import Foundation
@testable import HearthDomain
import Testing

/// The index of what the chats mean: what is read of a message, how the index is kept in a file, and which chats
/// are nearest to what was typed.
struct MeaningIndexTests {
    private static let moment = Date(timeIntervalSince1970: 1_800_000_000.125)

    /// What is kept of a chat whose messages have the given vectors.
    private func chat(_ vectors: [[Float]], modifiedAt: Date = MeaningIndexTests.moment) -> MeaningIndex.Chat {
        MeaningIndex.Chat(
            modifiedAt: modifiedAt,
            messageIDs: vectors.map { _ in Message.ID(UUID()) },
            fingerprints: vectors.indices.map { UInt64($0) &* 0x9e37_79b9_7f4a_7c15 },
            vectors: vectors.flatMap { MeaningIndex.stored($0) ?? [] }
        )
    }

    /// An index of the given chats, each a list of two-number vectors.
    private func index(_ chats: [[[Float]]]) -> (subject: MeaningIndex, ids: [Conversation.ID]) {
        var subject = MeaningIndex(model: "made-up-embedder", server: 0x0102_0304_0506_0708)
        let ids = chats.map { _ in Conversation.ID(UUID()) }
        for (id, vectors) in zip(ids, chats) {
            subject.set(chat(vectors), for: id, vectorLength: 2)
        }
        return (subject, ids)
    }

    @Test func `a message is read without its Markdown, on one line and cut short; one with too little in it is not read`() {
        let long = String(repeating: "word ", count: 1_000)

        #expect(MeaningIndex.text(of: Message(role: .user, text: "## Where to\n\n**travel** in `summer`?")) == "Where to travel in summer?")
        #expect(MeaningIndex.text(of: Message(role: .assistant, text: long))?.count == MeaningIndex.textLimit)
        #expect(MeaningIndex.text(of: Message(role: .user, text: "Thanks!")) == nil)
        #expect(MeaningIndex.text(of: Message(role: .user, text: "  \n ")) == nil)
        #expect(MeaningIndex.fingerprint("the same words") == MeaningIndex.fingerprint("the same words"))
        #expect(MeaningIndex.fingerprint("the same words") != MeaningIndex.fingerprint("other words"))
    }

    @Test func `a vector is kept at length one, a byte for each number, and one with no length is not kept`() {
        #expect(MeaningIndex.stored([3, 0, -4]) == [76, 0, -102])
        #expect(MeaningIndex.stored([0, 0]) == nil)
        #expect(MeaningIndex.stored([.nan, 1]) == nil)
    }

    @Test func `the index is written as bytes and read back as it was, the model, the server and the vector length with it`() throws {
        let made = index([[[1, 0], [0, 1]], [[0.6, 0.8]]])
        var subject = made.subject
        let ids = made.ids
        let empty = Conversation.ID(UUID())
        subject.set(chat([]), for: empty, vectorLength: 0)

        let data = subject.fileData
        let read = try #require(MeaningIndex(fileData: data))

        #expect(read == subject)
        #expect(read.model == "made-up-embedder")
        #expect(read.server == 0x0102_0304_0506_0708)
        // The server is eight bytes after the model's name, the lowest first.
        #expect(Array(data.dropFirst(4 + 4 + 4 + 16).prefix(8)) == [8, 7, 6, 5, 4, 3, 2, 1])
        #expect(read.dimension == 2)
        #expect(read.chats[ids[0]]?.modifiedAt == Self.moment)
        #expect(read.messageCount == 3)
        // The model's name, the server, three vectors of two bytes, and for each message and chat its identifier and number.
        #expect(data.count == 4 + 4 + 4 + 16 + 8 + 4 + 3 * (16 + 8 + 4) + 3 * (16 + 8) + 3 * 2)
    }

    @Test func `a file cut short, or one that is something else, is read as no index`() {
        let data = index([[[1, 0]], [[0, 1]]]).subject.fileData

        #expect(MeaningIndex(fileData: data.dropLast()) == nil)
        #expect(MeaningIndex(fileData: data + Data([0])) == nil)
        #expect(MeaningIndex(fileData: Data("{\"vectors\": []}".utf8)) == nil)
        #expect(MeaningIndex(fileData: Data()) == nil)
    }

    @Test func `vectors of another length than those kept are not taken in`() {
        let made = index([[[1, 0]]])
        var subject = made.subject
        let ids = made.ids
        let longer = MeaningIndex.Chat(modifiedAt: Self.moment, messageIDs: [Message.ID(UUID())], fingerprints: [1], vectors: [127, 0, 0])

        let isTakenIn = subject.set(longer, for: ids[0], vectorLength: 3)

        #expect(!isTakenIn)
        #expect(subject.dimension == 2)
        #expect(subject.chats[ids[0]]?.vectors == [127, 0])
    }

    @Test func `each chat is found once by its nearest message, nearest first, and with few messages only above a fixed floor`() {
        // The first chat's second message points the query's way; the second chat is near it; the third is not.
        let (subject, ids) = index([[[0, 1], [1, 0]], [[0.8, 0.6]], [[0.3, 0.95]], [[-1, 0]]])

        let hits = subject.nearest(to: [2, 0], among: ids)

        #expect(hits.map(\.conversationID) == [ids[0], ids[1]])
        #expect(hits.first?.messageID == subject.chats[ids[0]]?.messageIDs[1])
        #expect(abs((hits.first?.score ?? 0) - 1) < 0.01)
        #expect(abs((hits.last?.score ?? 0) - 0.8) < 0.01)
    }

    @Test func `only the chats asked about are looked at, no more are given than asked for, and a query of another length finds nothing`() {
        let (subject, ids) = index([[[1, 0]], [[0.9, 0.1]], [[0.8, 0.2]]])

        #expect(subject.nearest(to: [1, 0], among: [ids[1], ids[2]]).map(\.conversationID) == [ids[1], ids[2]])
        #expect(subject.nearest(to: [1, 0], among: ids, limit: 1).map(\.conversationID) == [ids[0]])
        #expect(subject.nearest(to: [1, 0, 0], among: ids).isEmpty)
        #expect(subject.nearest(to: [0, 0], among: ids).isEmpty)
    }

    @Test func `a chat is found only if it stands out from the rest and is alike enough at all`() {
        // Thirty-eight messages half alike to what is typed, as a model finds any two texts, in one chat.
        let alike = [[Float]](repeating: [0.5, 0.866], count: 38)
        let near = index([alike, [[1, 0]], [[0.6, 0.8]]])
        // Above the low floor, and still not found: it does not stand far enough above the mean.
        #expect(near.subject.nearest(to: [1, 0], among: near.ids).map(\.conversationID) == [near.ids[1]])

        // Far above a rest that is nothing like what is typed, and above the low floor: found.
        let rest = [[Float]](repeating: [0, 1], count: 39)
        let fair = index([rest, [[0.45, 0.893]]])
        #expect(fair.subject.nearest(to: [1, 0], among: fair.ids).map(\.conversationID) == [fair.ids[1]])

        // Far above the rest, and too little alike to be about the same thing: not found.
        let faint = index([rest, [[0.25, 0.968]]])
        #expect(faint.subject.nearest(to: [1, 0], among: faint.ids).isEmpty)
    }

    @Test func `the cut is the margin above the mean, never under the low floor, and fixed for few messages`() {
        #expect(abs(MeaningIndex.cut(count: 40, sum: 20) - 0.62) < 0.001)
        #expect(MeaningIndex.cut(count: 40, sum: 1) == MeaningIndex.lowFloor)
        #expect(MeaningIndex.cut(count: 19, sum: 19) == MeaningIndex.fewMessagesFloor)
        #expect(abs(MeaningIndex.cut(count: 20, sum: 10) - 0.62) < 0.001)
    }

    @Test(arguments: ["made-up-embedder:cloud", "embedder:335m-cloud", "openai::text-embedder", "", "  "])
    func `texts are never sent to a model the server passes on, or to a cloud provider's`(name: String) {
        #expect(!EmbeddingModelRule.allows(name))
    }

    @Test func `the models offered are those the server runs itself that make vectors, by what they say or by their name`() {
        #expect(EmbeddingModelRule.allows("made-up-embedder:latest"))
        #expect(EmbeddingModelRule.offers(name: "small-vectors", capabilities: ["embedding"], isPassedOn: false))
        #expect(EmbeddingModelRule.offers(name: "Made-Up-Embed-Text:latest", capabilities: nil, isPassedOn: false))
        #expect(!EmbeddingModelRule.offers(name: "made-up-chat:latest", capabilities: ["completion", "tools"], isPassedOn: false))
        #expect(!EmbeddingModelRule.offers(name: "made-up-embed", capabilities: ["embedding"], isPassedOn: true))
        #expect(!EmbeddingModelRule.offers(name: "made-up-embed:cloud", capabilities: ["embedding"], isPassedOn: false))
    }
}
