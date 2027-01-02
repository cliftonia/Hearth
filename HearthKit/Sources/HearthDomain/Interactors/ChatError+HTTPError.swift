import Foundation
import HearthData

extension ChatError {
    /// Gives transport and server failures a domain meaning; anything else passes through untouched.
    static func remapping(_ error: any Error) -> any Error {
        switch error {
        case HTTPError.server(let message):
            ChatError.server(message: message)
        case HTTPError.status(let code, let body):
            ChatError.server(message: body.isEmpty ? "HTTP \(code)" : "HTTP \(code): \(body)")
        case HTTPError.invalidResponse:
            ChatError.unreachable
        case let urlError as URLError where urlError.code != .cancelled:
            ChatError.unreachable
        // swiftlint:disable:next no_default_case - the switch is over any error at all
        default:
            error
        }
    }

    /// Gives a cloud provider's failures a domain meaning: a status the app has words of its own for becomes
    /// that failure, and any other keeps the provider's message. Anything else passes through untouched.
    static func cloudRemapping(_ error: any Error) -> any Error {
        if case HTTPError.status(let code, let body) = error {
            return cloudFailure(status: code, body: body).map(ChatError.cloud) ?? ChatError.server(message: body.isEmpty ? "HTTP \(code)" : body)
        }
        if error is CloudAddressError {
            return ChatError.cloud(.addressRefused)
        }
        // An answer that cannot be read is no answer.
        let remapped = error is DecodingError ? ChatError.unreachable : remapping(error)
        return remapped as? ChatError == .unreachable ? ChatError.cloud(.unreachable) : remapped
    }

    /// What a provider that answers a bad key with "bad request", as Gemini does, says of the key in its answer.
    private static let keyRejectedWords = ["api key not valid", "api_key_invalid"]

    /// The failure a provider's status stands for; `nil` for one that only the provider's message explains.
    private static func cloudFailure(status code: Int, body: String) -> CloudFailureKind? {
        let lowered = body.lowercased()
        if code == 401 || code == 403 || (code == 400 && keyRejectedWords.contains { lowered.contains($0) }) {
            return .keyRejected
        }
        if code == 402 {
            return .outOfCredit
        }
        if code == 429 {
            return .limitReached
        }
        if code == 404 {
            return .modelNotFound
        }
        return (500...599).contains(code) ? .providerTrouble : nil
    }
}
