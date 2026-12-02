import Foundation
import HearthCore
import HearthWatchLink
import os
import WatchConnectivity

/// The phone's end of the line to the watch.
///
/// The system calls it back on a queue of its own, and may launch the app in the background to do so; everything it
/// keeps is safe to share.
public final class PhoneWatchLinkService: NSObject, @unchecked Sendable {
    private let logger = Logger(for: PhoneWatchLinkService.self)
    private let requestStream: AsyncStream<WatchRequest>
    private let requestContinuation: AsyncStream<WatchRequest>.Continuation

    override public init() {
        (requestStream, requestContinuation) = AsyncStream.makeStream(of: WatchRequest.self)
        super.init()
    }

    /// Everything the watch asks, for the one listener the app has.
    public var requests: AsyncStream<WatchRequest> {
        requestStream
    }

    /// Opens the line. A device that cannot be paired with a watch, such as an iPad or a Mac, has none to open.
    public func start() {
        guard WCSession.isSupported() else {
            return
        }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Tells the watch something, if its app is open to hear it; what cannot be delivered is dropped.
    public func send(_ event: WatchEvent) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated, WCSession.default.isReachable else {
            return
        }
        do {
            let logger = logger
            WCSession.default.sendMessageData(try WatchLinkCodec.encode(event), replyHandler: nil) { error in
                logger.error("A message did not reach the watch: \(error.localizedDescription, privacy: .public)")
            }
        } catch {
            logger.error("A message for the watch could not be written: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension PhoneWatchLinkService: WCSessionDelegate {
    public func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        if let error {
            logger.error("The line to the watch did not open: \(error.localizedDescription, privacy: .public)")
        }
    }

    public func sessionDidBecomeInactive(_ session: WCSession) {}

    /// Another watch has been chosen; the line is opened afresh for it.
    public func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    public func session(_ session: WCSession, didReceiveMessageData messageData: Data, replyHandler: @escaping (Data) -> Void) {
        // The watch waits only to know that the request arrived; what comes of it is sent as events.
        replyHandler(Data())
        do {
            requestContinuation.yield(try WatchLinkCodec.decode(WatchRequest.self, from: messageData))
        } catch {
            logger.error("A message from the watch could not be read: \(error.localizedDescription, privacy: .public)")
        }
    }
}
