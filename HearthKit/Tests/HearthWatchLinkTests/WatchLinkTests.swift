import Foundation
@testable import HearthWatchLink
import Testing

struct WatchLinkTests {
    @Test func `a recording crosses the link as it was made`() throws {
        let audio = Data((0..<2_000).map { UInt8($0 % 251) })
        let request = WatchRequest.say(turnID: UUID(), audio: audio)

        let data = try WatchLinkCodec.encode(request)

        #expect(try WatchLinkCodec.decode(WatchRequest.self, from: data) == request)
        // Sound is carried as it is, not swollen into text.
        #expect(data.count < audio.count + 400)
    }

    @Test func `the phone's answers cross the link`() throws {
        let turnID = UUID()
        let status = WatchStatus(
            sessions: [WatchSession(id: "a", title: "Hike", updatedAt: Date(timeIntervalSince1970: 1_000))],
            modelNames: ["Large", "Small"],
            modelName: "Large"
        )
        let events: [WatchEvent] = [
            .status(status),
            .heard(turnID: turnID, text: "Hello"),
            .sentence(turnID: turnID, text: "Hi."),
            .finished(turnID: turnID),
            .failed(turnID: turnID, kind: .cannotListen)
        ]

        for event in events {
            #expect(try WatchLinkCodec.decode(WatchEvent.self, from: WatchLinkCodec.encode(event)) == event)
        }
    }
}

struct SpeechPauseDetectorTests {
    /// Feeds the detector one reading every tenth of a second and returns the first verdict that ends the recording.
    private func verdict(for decibels: [Double]) -> (verdict: SpeechPauseDetector.Verdict, seconds: Double) {
        var detector = SpeechPauseDetector()
        for (index, level) in decibels.enumerated() {
            let seconds = Double(index + 1) / 10
            let verdict = detector.read(decibels: level, at: seconds)
            if verdict != .keepListening {
                return (verdict, seconds)
            }
        }
        return (.keepListening, Double(decibels.count) / 10)
    }

    @Test func `speech then a pause sends the recording`() {
        let quiet = [Double](repeating: -55, count: 5)
        let speech = [Double](repeating: -20, count: 20)
        let pause = [Double](repeating: -55, count: 30)

        let result = verdict(for: quiet + speech + pause)

        #expect(result.verdict == .finished)
        // Speech ends at 2.5 s; the pause that follows must last 1.4 s.
        #expect(abs(result.seconds - 3.9) < 0.15)
    }

    @Test func `a short breath between words does not send it`() {
        let quiet = [Double](repeating: -55, count: 5)
        let speech = [Double](repeating: -20, count: 10)
        let breath = [Double](repeating: -55, count: 8)

        #expect(verdict(for: quiet + speech + breath + speech).verdict == .keepListening)
    }

    @Test func `silence is given up on`() {
        let result = verdict(for: [Double](repeating: -55, count: 150))

        #expect(result.verdict == .nothingSaid)
        #expect(abs(result.seconds - SpeechPauseDetector.patienceSeconds) < 0.15)
    }

    @Test func `a voice is heard over a noisy room`() {
        let room = [Double](repeating: -35, count: 5)
        let speech = [Double](repeating: -15, count: 15)
        let pause = [Double](repeating: -35, count: 20)

        #expect(verdict(for: room + speech + pause).verdict == .finished)
    }

    @Test func `the room's own noise is not taken for a voice`() {
        #expect(verdict(for: [Double](repeating: -35, count: 150)).verdict == .nothingSaid)
    }

    @Test func `someone already speaking as the recording starts is still heard`() {
        let speech = [Double](repeating: -12, count: 20)
        let pause = [Double](repeating: -50, count: 20)

        #expect(verdict(for: speech + pause).verdict == .finished)
    }

    @Test func `a long speech is sent before it outgrows one message`() {
        let result = verdict(for: [Double](repeating: -55, count: 5) + [Double](repeating: -15, count: 400))

        #expect(result.verdict == .finished)
        #expect(abs(result.seconds - SpeechPauseDetector.longestSeconds) < 0.15)
    }

    @Test(arguments: [(-80.0, 0.0), (-50.0, 0.0), (-25.0, 0.5), (0.0, 1.0), (6.0, 1.0)])
    func `loudness is drawn as a share`(decibels: Double, share: Double) {
        #expect(SpeechPauseDetector.level(decibels: decibels) == share)
    }
}
