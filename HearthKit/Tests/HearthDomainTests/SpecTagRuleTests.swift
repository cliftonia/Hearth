import Foundation
@testable import HearthDomain
import Testing

/// The tag rule's vectors in the shared `Spec` folder, which the Android app's tests read too.
///
/// Texts are compared scalar by scalar: Swift holds a composed letter and the same letter decomposed to be equal,
/// which would let a tag that was not composed pass.
struct SpecTagRuleTests {
    private struct TagCase: Decodable {
        let note: String
        let input: String
        let tags: [String]
        let keys: [String]
    }

    private struct InUseTag: Decodable {
        let name: String
        let key: String
        let count: Int
    }

    private struct InUseCase: Decodable {
        let note: String
        let chats: [[String]]
        let expected: [InUseTag]
    }

    private struct TagFile: Decodable {
        let cases: [TagCase]
        let inUse: [InUseCase]
    }

    /// The scalars of each text, by which two lists of texts are compared exactly.
    private func scalars(_ texts: [String]) -> [[UInt32]] {
        texts.map { $0.unicodeScalars.map(\.value) }
    }

    @Test func `what is typed becomes the tags and keys the vectors say, and cleaning them again changes nothing`() throws {
        let file = try Spec.load(TagFile.self, "vectors/tag_rule.json")
        #expect(file.cases.count > 40)
        for vector in file.cases {
            let tags = TagRule.tags(in: vector.input)

            #expect(scalars(Array(tags.prefix(TagRule.maximumCount))) == scalars(vector.tags), "\(vector.note)")
            #expect(scalars(TagRule.cleaned([vector.input])) == scalars(vector.tags), "\(vector.note)")
            #expect(scalars(vector.tags.map(TagRule.key)) == scalars(vector.keys), "\(vector.note)")
            // A chat saved with these tags reads them back as they are.
            #expect(scalars(TagRule.cleaned(vector.tags)) == scalars(vector.tags), "\(vector.note)")
            #expect(scalars(vector.tags.flatMap { TagRule.tags(in: $0) }) == scalars(vector.tags), "\(vector.note)")
        }
    }

    @Test func `the tags in use are counted, spelled and ordered as the vectors say`() throws {
        for vector in try Spec.load(TagFile.self, "vectors/tag_rule.json").inUse {
            let counts = TagRule.counts(in: vector.chats)

            #expect(scalars(counts.map(\.name)) == scalars(vector.expected.map(\.name)), "\(vector.note)")
            #expect(scalars(counts.map(\.id)) == scalars(vector.expected.map(\.key)), "\(vector.note)")
            #expect(counts.map(\.count) == vector.expected.map(\.count), "\(vector.note)")
        }
    }
}
