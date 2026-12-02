import Foundation
import HearthData
import HearthWatchLink

/// How the domain reaches the watch.
public struct WatchLinkProvider: Sendable {
    /// Opens the line, once, as the app starts.
    public let start: @Sendable () -> Void
    /// Everything the watch asks. There is one stream, for one listener.
    public let requests: @Sendable () -> AsyncStream<WatchRequest>
    /// Tells the watch something, if its app is open to hear it.
    public let send: @Sendable (WatchEvent) -> Void

    public init(
        start: @escaping @Sendable () -> Void,
        requests: @escaping @Sendable () -> AsyncStream<WatchRequest>,
        send: @escaping @Sendable (WatchEvent) -> Void
    ) {
        self.start = start
        self.requests = requests
        self.send = send
    }
}

/// How the domain turns a recording of speech into words.
public struct RecordingTranscriptionProvider: Sendable {
    /// The words in a recording; empty if it holds none.
    public let transcribe: @Sendable (Data) async throws -> String

    public init(transcribe: @escaping @Sendable (Data) async throws -> String) {
        self.transcribe = transcribe
    }
}

public extension WatchLinkProvider {
    /// Backed by the system's link between a phone and its watch.
    static func live(service: PhoneWatchLinkService = PhoneWatchLinkService()) -> WatchLinkProvider {
        WatchLinkProvider(start: { service.start() }, requests: { service.requests }, send: { service.send($0) })
    }
}

public extension RecordingTranscriptionProvider {
    /// Backed by the phone's own speech recogniser.
    static func live(service: RecordingTranscriptionService = RecordingTranscriptionService()) -> RecordingTranscriptionProvider {
        RecordingTranscriptionProvider(transcribe: { try await service.transcribe($0) })
    }
}
