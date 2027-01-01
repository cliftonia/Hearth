import Foundation
import HearthDomain
@testable import HearthUI
import HearthWatchLink
import os
import Testing

@MainActor
struct WatchRelayTests {
    /// A relay whose phone, recogniser and chat are stand-ins that record what was asked of them.
    @MainActor
    final class Fixture {
        let sent = OSAllocatedUnfairLock(initialState: [WatchEvent]())
        var heard: Result<String, any Error> = .success("What should I pack?")
        var reply = ["Water, a warm ", "layer and a map. Enjoy", " the walk."]
        var savedChats = ["11111111-1111-1111-1111-111111111111"]
        /// What the phone's speech server makes of a sentence; `nil` when there is none.
        var voiced: Data?
        private(set) var asked: [String] = []
        private(set) var opened: [String] = []
        private(set) var newChats = 0
        private(set) var stops = 0
        private(set) var chosenModel = ""

        var events: [WatchEvent] {
            sent.withLock { $0 }
        }

        func makeTestSubject() -> WatchRelay {
            let sent = sent
            let chat = WatchRelay.Chat(
                loadSaved: {},
                loadModels: {},
                status: { [unowned self] in WatchStatus(modelNames: ["Large", "Small"], modelName: chosenModel) },
                newChat: { [unowned self] in newChats += 1 },
                openChat: { [unowned self] id in
                    opened.append(id)
                    return savedChats.contains(id)
                },
                chooseModel: { [unowned self] name, _ in chosenModel = name },
                runTurn: { [unowned self] words, onDelta in
                    asked.append(words)
                    reply.forEach(onDelta)
                },
                stopTurn: { [unowned self] in stops += 1 },
                voice: { [unowned self] _ in voiced }
            )
            return WatchRelay(dependencies: WatchRelay.Dependencies(
                link: WatchLinkProvider(start: {}, requests: { AsyncStream { $0.finish() } }, send: { event in sent.withLock { $0.append(event) } }),
                transcription: RecordingTranscriptionProvider { [unowned self] _ in try await MainActor.run { try heard.get() } },
                chat: chat,
                holdBackgroundTime: { {} }
            ))
        }
    }

    private struct Failure: Error {}

    @Test func `what was said is answered a sentence at a time`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        let turnID = UUID()

        await subject.handle(.startSession)
        await subject.handle(.say(turnID: turnID, audio: Data([1])))
        await subject.waitForTurn()

        #expect(fixture.newChats == 1)
        #expect(fixture.asked == ["What should I pack?"])
        #expect(fixture.events.prefix(4) == [
            .heard(turnID: turnID, text: "What should I pack?"),
            .sentence(turnID: turnID, text: "Water, a warm layer and a map."),
            .sentence(turnID: turnID, text: "Enjoy the walk."),
            .finished(turnID: turnID)
        ])
        // The list on the watch is brought up to date once the conversation has changed.
        #expect(fixture.events.last == .status(WatchStatus(modelNames: ["Large", "Small"], modelName: "")))
    }

    @Test func `with a speech server the reply goes as sound, a long sentence in parts`() async {
        let fixture = Fixture()
        fixture.reply = ["Hello there."]
        fixture.voiced = Data(repeating: 7, count: WatchLinkCodec.clipPartSize + 10)
        let subject = fixture.makeTestSubject()
        let turnID = UUID()

        await subject.handle(.say(turnID: turnID, audio: Data([1])))
        await subject.waitForTurn()

        #expect(fixture.events.dropFirst().prefix(3) == [
            .clip(turnID: turnID, text: "Hello there.", audio: Data(repeating: 7, count: WatchLinkCodec.clipPartSize), isLast: false),
            .clip(turnID: turnID, text: "Hello there.", audio: Data(repeating: 7, count: 10), isLast: true),
            .finished(turnID: turnID)
        ])
    }

    @Test func `a recording with no words asks nothing of the model`() async {
        let fixture = Fixture()
        fixture.heard = .success("  ")
        let subject = fixture.makeTestSubject()
        let turnID = UUID()

        await subject.handle(.say(turnID: turnID, audio: Data()))
        await subject.waitForTurn()

        #expect(fixture.asked.isEmpty)
        #expect(fixture.events == [.failed(turnID: turnID, kind: .nothingHeard)])
    }

    @Test func `a recording that cannot be understood says so`() async {
        let fixture = Fixture()
        fixture.heard = .failure(Failure())
        let subject = fixture.makeTestSubject()
        let turnID = UUID()

        await subject.handle(.say(turnID: turnID, audio: Data()))
        await subject.waitForTurn()

        #expect(fixture.asked.isEmpty)
        #expect(fixture.events == [.failed(turnID: turnID, kind: .cannotListen)])
    }

    @Test func `a model that says nothing is reported`() async {
        let fixture = Fixture()
        fixture.reply = []
        let subject = fixture.makeTestSubject()
        let turnID = UUID()

        await subject.handle(.say(turnID: turnID, audio: Data()))
        await subject.waitForTurn()

        #expect(fixture.events.contains(.failed(turnID: turnID, kind: .cannotAnswer)))
        #expect(!fixture.events.contains(.finished(turnID: turnID)))
    }

    @Test func `a conversation that has gone is not spoken into`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        let turnID = UUID()

        await subject.handle(.resumeSession(id: "gone"))
        await subject.handle(.say(turnID: turnID, audio: Data()))
        await subject.waitForTurn()

        #expect(fixture.opened == ["gone"])
        #expect(fixture.asked.isEmpty)
        #expect(fixture.events == [.failed(turnID: turnID, kind: .sessionMissing)])
    }

    @Test func `a saved conversation is carried on`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        let turnID = UUID()

        await subject.handle(.resumeSession(id: fixture.savedChats[0]))
        await subject.handle(.say(turnID: turnID, audio: Data()))
        await subject.waitForTurn()

        #expect(fixture.asked == ["What should I pack?"])
        #expect(fixture.events.contains(.finished(turnID: turnID)))
    }

    @Test func `choosing a model answers with the choice`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()

        await subject.handle(.chooseModel(name: "Small"))

        #expect(fixture.events == [.status(WatchStatus(modelNames: ["Large", "Small"], modelName: "Small"))])
    }

    @Test func `asking how things stand is answered`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()

        await subject.handle(.status)

        // Once with the conversations, and again when the models have been fetched.
        #expect(fixture.events == [WatchEvent](repeating: .status(WatchStatus(modelNames: ["Large", "Small"], modelName: "")), count: 2))
    }
}
