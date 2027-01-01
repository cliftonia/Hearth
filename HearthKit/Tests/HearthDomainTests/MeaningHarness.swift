import Foundation
@testable import HearthDomain
import os

/// A chat server that makes vectors without a network, and the file an index is kept in, for the tests of searching
/// by meaning. A text's vector says what it is about: how often it speaks of travel, how often of money, and
/// whether of neither.
final class MeaningHarness: Sendable {
    /// What a server that answers, and refuses what it was sent, throws.
    struct Refused: Error {}

    /// Keeps requests waiting until a test lets them go, whether or not they were cancelled meanwhile.
    actor Gate {
        private var arrivalCount = 0
        private var isOpen = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func wait() async {
            arrivalCount += 1
            if !isOpen {
                await withCheckedContinuation { waiting.append($0) }
            }
        }

        /// Lets go of the requests that wait, and of every one that comes after.
        func open() {
            isOpen = true
            waiting.forEach { $0.resume() }
            waiting = []
        }

        /// Returns once a request waits.
        func arrival() async {
            while arrivalCount == 0 {
                await Task.yield()
            }
        }
    }

    struct State: Sendable {
        /// The texts sent, one list for each request, and the model each was sent to.
        var asked: [[String]] = []
        var models: [String] = []
        /// The server each request was sent to.
        var servers: [URL] = []
        /// How often each index's file was written.
        var saveCount = 0
        var passagesSaveCount = 0
        /// The index's file as last written; `nil` when there is none.
        var file: Data?
        /// The file of the passages' index as last written; `nil` when there is none.
        var passagesFile: Data?
        var deleteCount = 0
        /// Whether the server answers.
        var isOff = false
        /// A text the server refuses any request that holds.
        var refusedText: String?
        /// The model whose requests wait at the gate; `nil` when none does.
        var heldModel: String?
        /// How many numbers a vector has.
        var length = 3
    }

    static let target = MeaningSearchInteractor.Target(baseURL: URL(filePath: "/made-up-server"), model: "made-up-embedder")
    static let moment = Date(timeIntervalSince1970: 1_800_000_000)
    private static let travelWords = ["holiday", "travel", "summer"]
    private static let moneyWords = ["tax", "invoice", "budget"]

    let state = OSAllocatedUnfairLock(initialState: State())
    let gate = Gate()

    /// Every text sent so far, in order.
    var askedTexts: [String] {
        state.withLock { $0.asked.flatMap { $0 } }
    }

    /// What was last read of what the test keeps.
    var current: State {
        state.withLock { $0 }
    }

    /// The index as its file holds it.
    var savedIndex: MeaningIndex? {
        state.withLock { $0.file }.flatMap(MeaningIndex.init(fileData:))
    }

    /// The index of passages as its file holds it.
    var savedPassages: PassageIndex? {
        state.withLock { $0.passagesFile }.flatMap(PassageIndex.init(fileData:))
    }

    /// A reference file of the given passages, each a line as long as a passage, so that it is cut where they join.
    /// A passage is its words and then padding that is about nothing.
    static func file(_ name: String, passages: [String]) -> AttachedDocument {
        let length = PassageFinder().passageLength - 1
        let lines = passages.map { $0 + " " + String(repeating: "x", count: length - $0.count - 1) }
        return AttachedDocument(name: name, text: lines.joined(separator: "\n"))
    }

    var provider: MeaningSearchDataProvider {
        MeaningSearchDataProvider(
            embed: { [state, gate] server, model, texts in
                let answer: [[Float]] = try state.withLock { state in
                    guard !state.isOff else {
                        throw URLError(.cannotConnectToHost)
                    }
                    state.asked.append(texts)
                    state.models.append(model)
                    state.servers.append(server)
                    if let refused = state.refusedText, texts.contains(refused) {
                        throw Refused()
                    }
                    return texts.map { Self.vector(for: $0, length: state.length) }
                }
                if state.withLock({ $0.heldModel }) == model {
                    await gate.wait()
                }
                return answer
            },
            fetchModels: { _ in [MeaningHarness.target.model] },
            load: { [state] in state.withLock { $0.file } },
            save: { [state] data in
                state.withLock { state in
                    state.file = data
                    state.saveCount += 1
                }
            },
            loadPassages: { [state] in state.withLock { $0.passagesFile } },
            savePassages: { [state] data in
                state.withLock { state in
                    state.passagesFile = data
                    state.passagesSaveCount += 1
                }
            },
            delete: { [state] in
                state.withLock { state in
                    state.file = nil
                    state.passagesFile = nil
                    state.deleteCount += 1
                }
            }
        )
    }

    /// What a text is about, as a vector.
    static func vector(for text: String, length: Int) -> [Float] {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        let travel = Float(words.filter(travelWords.contains).count)
        let money = Float(words.filter(moneyWords.contains).count)
        return [travel, money, travel + money == 0 ? 1 : 0] + [Float](repeating: 0, count: length - 3)
    }

    /// A chat with the given title and messages, the user's and the app's by turns.
    static func chat(_ title: String, _ texts: [String], isPrivate: Bool = false, projectID: Project.ID? = nil) -> Conversation {
        let messages = texts.enumerated().map { Message(role: $0.offset.isMultiple(of: 2) ? .user : .assistant, text: $0.element) }
        return Conversation(title: title, messages: messages, isPrivate: isPrivate, projectID: projectID, createdAt: moment, updatedAt: moment)
    }
}
