import Foundation
@testable import HearthDomain
import Testing

/// The index of passages: its file, what it finds, and how what it finds is fitted to the prompt's allowance.
struct PassageIndexTests {
    private static let first = AttachedDocument.ID(UUID())
    private static let second = AttachedDocument.ID(UUID())

    private func passage(_ id: AttachedDocument.ID, _ ordinal: Int, length: Int = 1000) -> DocumentPassage {
        DocumentPassage(documentID: id, name: "file", ordinal: ordinal, page: nil, text: String(repeating: "a", count: length))
    }

    private func makeTestSubject() -> PassageIndex {
        var index = PassageIndex(model: "made-up-embedder", server: 0x0102_0304_0506_0708)
        // Three passages read of four, then a whole file of two.
        index.set(PassageIndex.File(fingerprint: 7, passageCount: 4, vectors: [127, 0, 0, 0, 127, 0, 90, 90, 0]), for: Self.first, vectorLength: 3)
        index.set(PassageIndex.File(fingerprint: 9, passageCount: 2, vectors: [0, 0, 127, 127, 0, 0]), for: Self.second, vectorLength: 3)
        return index
    }

    @Test func `the index is read back from its file as it was written`() throws {
        let index = makeTestSubject()

        let read = try #require(PassageIndex(fileData: index.fileData))

        #expect(read == index)
        #expect(read.server == 0x0102_0304_0506_0708)
        #expect(read.readCount(of: Self.first, fingerprint: 7) == 3)
        #expect(!read.isWhole(Self.first, fingerprint: 7))
        #expect(read.isWhole(Self.second, fingerprint: 9))
        #expect(!read.isWhole(Self.second, fingerprint: 10))
    }

    @Test func `the file begins with its own mark, and a file cut short or of another kind is not read`() {
        let data = makeTestSubject().fileData

        #expect(data.prefix(4) == Data("HPI2".utf8))
        #expect(PassageIndex(fileData: data.dropLast(2)) == nil)
        #expect(PassageIndex(fileData: Data("HMI3".utf8) + data.dropFirst(4)) == nil)
        // The layout before the server was kept: which server made it cannot be told.
        #expect(PassageIndex(fileData: Data("HPI1".utf8) + data.dropFirst(4)) == nil)
        #expect(PassageIndex(fileData: Data()) == nil)
    }

    @Test func `a file that says more passages than can be counted is read as no index, and ends nothing`() {
        var data = Data("HPI2".utf8)
        // A vector length, no model name, a server, one file, its identifier and fingerprint, and two counts,
        // each count the largest there is.
        data.append(number: UInt32.max)
        data.append(number: UInt32(0))
        data.append(number: UInt64(1))
        data.append(number: UInt32(1))
        data.append(identifier: UUID())
        data.append(number: UInt64(7))
        data.append(number: UInt32.max)
        data.append(number: UInt32.max)

        #expect(PassageIndex(fileData: data) == nil)
    }

    @Test func `vectors of another length than the index's are not taken in`() {
        var index = makeTestSubject()

        let wasTaken = index.set(PassageIndex.File(fingerprint: 1, passageCount: 1, vectors: [1, 2]), for: AttachedDocument.ID(UUID()), vectorLength: 2)

        #expect(!wasTaken)
        #expect(index.files.count == 2)
    }

    @Test func `the nearest passages come nearest first, from the files asked for only, with those under the floor left out`() {
        let index = makeTestSubject()

        let both = index.nearest(to: [1, 0, 0], among: [Self.first, Self.second])
        let one = index.nearest(to: [1, 0, 0], among: [Self.second])

        #expect(Set(both.prefix(2).map(\.documentID)) == [Self.first, Self.second])
        #expect(both.prefix(2).allSatisfy { $0.score > 0.99 })
        #expect(both.map(\.place).last == 2)
        #expect(both.count == 3)
        #expect(one.map(\.place) == [1])
        #expect(index.nearest(to: [1, 0], among: [Self.first]).isEmpty)
    }

    @Test func `passages are taken best first until the allowance is used, a long one passed over for a shorter that fits`() {
        let passages = [passage(Self.first, 1, length: 600), passage(Self.first, 2, length: 600), passage(Self.first, 3, length: 300)]

        let chosen = PassageIndex.fit(passages, allowance: 1000)

        #expect(chosen.map(\.ordinal) == [1, 3])
    }

    @Test func `a file is held to half the allowance while another has passages, and what is left over goes to it after`() {
        let passages = (1...8).map { passage(Self.first, $0) } + [passage(Self.second, 1)]

        let chosen = PassageIndex.fit(passages, allowance: 8000)

        // Four of the first by its share, the second's one, then three more of the first in the room left.
        #expect(chosen.map(\.ordinal) == [1, 2, 3, 4, 1, 5, 6, 7])
        #expect(chosen[4].documentID == Self.second)
        #expect(chosen.reduce(0) { $0 + $1.text.count } <= 8000)
    }

    @Test func `the only file with passages may fill the allowance`() {
        let chosen = PassageIndex.fit((1...8).map { passage(Self.first, $0) }, allowance: 6000)

        #expect(chosen.count == 6)
    }
}
