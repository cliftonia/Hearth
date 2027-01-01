import Foundation

/// A secret key for a service, held so that it cannot be written out by accident: printing it, describing it,
/// reflecting it or putting it in a string shows nothing of the key. It is not `Codable`, so it cannot be saved
/// with settings or sent with sync either. The key itself is read only through `revealed`.
public struct APIKey: Sendable, Equatable {
    /// How long a key must be before its last characters are shown: of a short key they would be too much.
    private static let shortestHinted = 20

    private let secret: String

    /// The key as typed or pasted, without the space around it. `nil` for an empty key, and for one with anything
    /// inside it but the printable ASCII characters: a space, a line break, a control character, or a letter or
    /// sign from beyond ASCII, which no key has and no header may carry.
    public init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let isClean = trimmed.unicodeScalars.allSatisfy { (0x21...0x7E).contains($0.value) }
        guard !trimmed.isEmpty, isClean else {
            return nil
        }
        secret = trimmed
    }

    /// The key itself, for the one header it is sent in and for the Keychain. Nothing else should ask for it.
    public var revealed: String { secret }

    /// The last four characters, by which the user can tell one key from another; empty for a key too short for
    /// four characters to be a small part of it.
    public var hint: String {
        secret.count >= Self.shortestHinted ? String(secret.suffix(4)) : ""
    }

    /// The text with every appearance of the key taken out, for a message from a service that may repeat it.
    public func scrubbing(_ text: String) -> String {
        text.replacingOccurrences(of: secret, with: "…")
    }
}

extension APIKey: CustomStringConvertible {
    public var description: String { "APIKey(hidden)" }
}

extension APIKey: CustomDebugStringConvertible {
    public var debugDescription: String { description }
}

extension APIKey: CustomReflectable {
    /// Nothing inside is shown to a mirror, so a dump of whatever holds the key does not hold the key.
    public var customMirror: Mirror {
        Mirror(self, children: [])
    }
}
