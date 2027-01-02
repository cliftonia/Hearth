import Foundation
import HearthCore

/// One line of a stream of server-sent events, as the chat services write them: each piece of a reply is a line of
/// `data:` holding JSON. The name of the event, which some services give on a line of its own, is in the JSON too,
/// so that line is skipped along with comments, which services send to keep the connection open.
enum ServerSentLine: Equatable {
    /// What follows `data:`.
    case data(String)
    /// The line that some services end a stream with.
    case done
    /// A comment, an event's name, or anything else that carries no part of the reply.
    case skipped

    init(_ line: String) {
        guard line.hasPrefix("data:") else {
            self = .skipped
            return
        }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" {
            self = .done
        } else {
            self = payload.isEmpty ? .skipped : .data(payload)
        }
    }
}

/// Gathers the bytes of a stream into its lines. A line ends at a line feed and nowhere else; a carriage return
/// before it is dropped. A line longer than any event is refused, so that an answer with no line feeds in it cannot
/// fill the memory.
struct ServerSentLineBuffer {
    /// The longest line that is read, in bytes: about a megabyte, far more than a piece of a reply takes.
    static let maximumLength = 1_000_000

    private var bytes: [UInt8] = []

    /// Adds a byte, and gives the line it ends, if it ends one. Thrown as `HTTPError.invalidResponse` when the
    /// line has grown past `maximumLength`.
    mutating func append(_ byte: UInt8) throws -> String? {
        guard byte != 0x0A else {
            return take()
        }
        guard bytes.count < Self.maximumLength else {
            throw HTTPError.invalidResponse
        }
        bytes.append(byte)
        return nil
    }

    /// What is left once the stream has ended: a last line with no line feed after it, or `nil` when there is none.
    mutating func finish() -> String? {
        bytes.isEmpty ? nil : take()
    }

    private mutating func take() -> String {
        if bytes.last == 0x0D {
            bytes.removeLast()
        }
        defer { bytes.removeAll(keepingCapacity: true) }
        return String(decoding: bytes, as: UTF8.self)
    }
}

/// Refuses to be sent on to another address. A cloud provider's request carries the user's key and their words,
/// and neither is to follow a redirect to a host the user did not choose.
final class RedirectRefuser: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

extension URLSession {
    /// The session cloud providers are reached with: it keeps no cache, cookies or credentials, follows no
    /// redirects, and waits as long for a model that thinks before it answers as the user's own server is waited for.
    public static let hearthCloud: URLSession = cloud()

    /// A session for cloud providers. `protocolClasses` lets a test answer in a provider's place.
    static func cloud(protocolClasses: [AnyClass]? = nil) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 300
        configuration.timeoutIntervalForResource = 1800
        configuration.waitsForConnectivity = false
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        if let protocolClasses {
            configuration.protocolClasses = protocolClasses
        }
        return URLSession(configuration: configuration, delegate: RedirectRefuser(), delegateQueue: nil)
    }

    /// The body of a provider's answer. A failure status is thrown with the provider's own message, without the key.
    func cloudData(for request: URLRequest, key: APIKey?) async throws -> Data {
        let (data, response) = try await data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw HTTPError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw HTTPError.cloudFailure(code: http.statusCode, body: data, key: key)
        }
        return data
    }

    /// A provider's reply as it is written: each event decoded from a line of `data:`, until the stream ends or
    /// the line that says it is done. A line that cannot be read as an event is passed over, since providers add
    /// kinds of event as they please. `check` throws for an event that reports a failure. An answer that ends
    /// without one line of `data:` was no stream of events at all, and is thrown as `HTTPError.invalidResponse`
    /// rather than taken for an empty reply. Stopping the stream stops the request.
    func cloudEvents<Event: Decodable & Sendable>(
        _ type: Event.Type,
        key: APIKey?,
        request: @escaping @Sendable () throws -> URLRequest,
        check: @escaping @Sendable (Event) throws -> Void
    ) -> AsyncThrowingStream<Event, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await self.bytes(for: try request())
                    guard let http = response as? HTTPURLResponse else {
                        throw HTTPError.invalidResponse
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        throw HTTPError.cloudFailure(code: http.statusCode, body: try await Self.clue(from: bytes), key: key)
                    }
                    try await Self.readEvents(type, from: bytes, check: check) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Reads the answer line by line and hands on each event. The lines are told apart by the line feed alone, as
    /// the format has it: a separator such as U+2028 inside the JSON is part of the words, not the end of a line.
    private static func readEvents<Event: Decodable & Sendable>(
        _ type: Event.Type,
        from bytes: URLSession.AsyncBytes,
        check: @Sendable (Event) throws -> Void,
        yield: (Event) -> Void
    ) async throws {
        let decoder = JSONDecoder()
        var lines = ServerSentLineBuffer()
        var hasData = false
        // Reads one line, and says whether it was the one that ends the stream.
        func isLast(_ line: String) throws -> Bool {
            switch ServerSentLine(line) {
            case .data(let payload):
                hasData = true
                if let event = try? decoder.decode(type, from: Data(payload.utf8)) {
                    try check(event)
                    yield(event)
                }
                return false
            case .done:
                hasData = true
                return true
            case .skipped:
                return false
            }
        }
        for try await byte in bytes {
            if let line = try lines.append(byte), try isLast(line) {
                return
            }
        }
        // A last line with no line feed after it still counts.
        if let line = lines.finish() {
            _ = try isLast(line)
        }
        guard hasData else {
            throw HTTPError.invalidResponse
        }
    }

    /// The start of a failed answer's body, which is all of it that is read.
    private static func clue(from bytes: URLSession.AsyncBytes) async throws -> Data {
        var body = Data()
        for try await byte in bytes {
            body.append(byte)
            if body.count >= HTTPError.cloudClueLength {
                break
            }
        }
        return body
    }
}

extension HTTPError {
    /// How much of a provider's failed answer is read to find its message.
    static let cloudClueLength = 4000

    /// A provider's failure status with the message it gave, or the start of its body when no message is found.
    /// The key is taken out of the text, should the provider have repeated it.
    ///
    /// OpenAI answers an account with no credit as it does one that asks too often, with a 429, and tells them apart
    /// in the body alone. Want of credit is given the status that means it, 402, as other providers give it.
    static func cloudFailure(code: Int, body: Data, key: APIKey?) -> HTTPError {
        let object = cloudObject(in: body)
        let error = object?["error"] as? [String: Any]
        let isOutOfCredit = code == 429 && saysOutOfCredit([error?["code"], error?["type"]].compactMap { $0 as? String })
        return .status(code: isOutOfCredit ? 402 : code, body: cloudMessage(in: body, object: object, key: key))
    }

    /// Whether the names a refusal goes by say it is for want of credit, or for a spending limit the account has reached.
    static func saysOutOfCredit(_ marks: [String]) -> Bool {
        marks.contains { mark in ["insufficient_quota", "credit_balance", "spend_limit", "usage_limit"].contains { mark.contains($0) } }
    }

    /// A provider's answer as an object; some put the whole of it in a list.
    private static func cloudObject(in body: Data) -> [String: Any]? {
        let json = try? JSONSerialization.jsonObject(with: body)
        return (json as? [String: Any]) ?? (json as? [[String: Any]])?.first
    }

    /// The message of a failure a provider reported inside a stream, without the key. With a status of its own,
    /// as some providers give, it is the failure that status stands for.
    static func cloudFailure(message: String?, code: Int?, key: APIKey?) -> HTTPError {
        let text = String((key?.scrubbing(message ?? "") ?? message ?? "").prefix(bodyClueLength))
        if let code, (400..<600).contains(code) {
            return .status(code: code, body: text)
        }
        return .server(message: text)
    }

    /// Providers agree on where the message is: `error.message`.
    private static func cloudMessage(in body: Data, object: [String: Any]?, key: APIKey?) -> String {
        let nested = (object?["error"] as? [String: Any])?["message"] as? String
        let message = nested ?? (object?["error"] as? String) ?? (object?["message"] as? String) ?? String(decoding: body, as: UTF8.self)
        return String((key?.scrubbing(message) ?? message).prefix(bodyClueLength))
    }
}
