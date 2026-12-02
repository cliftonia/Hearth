import Foundation
import HearthWatchLink
import os
import WatchConnectivity

/// Why a request did not reach the phone.
enum WatchLinkError: Error {
    /// The iPhone is out of range, switched off, or has never had Hearth opened on it.
    case phoneUnreachable
}

/// The watch's end of the line to the phone.
///
/// The system calls it back on a queue of its own; everything it keeps is behind a lock or safe to share.
final class WatchLinkService: NSObject, @unchecked Sendable {
    private let session = WCSession.default
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Hearth", category: "WatchLinkService")
    private let eventStream: AsyncStream<WatchEvent>
    private let eventContinuation: AsyncStream<WatchEvent>.Continuation
    /// How often, and how many times, the line is looked at while it opens: three seconds in all.
    private static let openingCheck: Duration = .milliseconds(100)
    private static let openingChecks = 30

    override init() {
        (eventStream, eventContinuation) = AsyncStream.makeStream(of: WatchEvent.self)
        super.init()
        session.delegate = self
        session.activate()
    }

    /// Everything the phone says, for the one listener the app has.
    var events: AsyncStream<WatchEvent> {
        eventStream
    }

    /// Returns once the phone has taken the request; what it makes of it arrives through `events`.
    func send(_ request: WatchRequest) async throws {
        let data = try WatchLinkCodec.encode(request)
        try await opened()
        guard session.isReachable else {
            throw WatchLinkError.phoneUnreachable
        }
        let session = session
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            session.sendMessageData(data) { _ in
                continuation.resume()
            } errorHandler: { error in
                continuation.resume(throwing: error)
            }
        }
    }

    /// Waits for the system to open the line, which it does soon after launch, and gives up if it does not.
    private func opened() async throws {
        for _ in 0..<Self.openingChecks where session.activationState != .activated {
            try await Task.sleep(for: Self.openingCheck)
        }
        guard session.activationState == .activated else {
            throw WatchLinkError.phoneUnreachable
        }
    }
}

extension WatchLinkService: WCSessionDelegate {
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        if let error {
            logger.error("The line to the phone did not open: \(error.localizedDescription, privacy: .public)")
        }
    }

    func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        do {
            eventContinuation.yield(try WatchLinkCodec.decode(WatchEvent.self, from: messageData))
        } catch {
            logger.error("A message from the phone could not be read: \(error.localizedDescription, privacy: .public)")
        }
    }
}
