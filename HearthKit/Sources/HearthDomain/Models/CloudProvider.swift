import Foundation

/// A service outside the user's own server that models can be reached at with the user's own key.
public enum CloudProviderKind: String, CaseIterable, Codable, Sendable {
    case openAI = "openai"
    case gemini
    case openRouter = "openrouter"
    case anthropic
    /// Any service that speaks the OpenAI chat format, at an address the user gives.
    case custom

    /// Where the provider is reached; `nil` for the custom one, whose address is the user's to give.
    public var fixedURL: URL? {
        switch self {
        case .openAI:
            URL(string: "https://api.openai.com/v1")
        case .gemini:
            URL(string: "https://generativelanguage.googleapis.com/v1beta/openai")
        case .openRouter:
            URL(string: "https://openrouter.ai/api/v1")
        case .anthropic:
            URL(string: "https://api.anthropic.com")
        case .custom:
            nil
        }
    }
}

/// The service the user has set up as the custom provider. Neither part is secret; its key, if it has one, is kept
/// apart in the Keychain.
public struct CustomProvider: Codable, Sendable, Equatable {
    /// What the user calls it.
    public let name: String
    /// Its address as typed, up to and including the part every path is under, such as `/v1`.
    public let address: String

    public init(name: String, address: String) {
        self.name = name
        self.address = address
    }

    /// The address as a URL, read as the servers' addresses are (`ServerSettings.url(from:)`).
    public var url: URL? {
        ServerSettings.url(from: address)
    }
}

/// Why a cloud provider could not be used, in terms a screen can explain.
public enum CloudFailureKind: Sendable, Equatable {
    /// No key is saved for the provider, or the custom provider has no address.
    case notSetUp
    /// The provider would not accept the key, or the key may not use the model.
    case keyRejected
    /// Too many requests, or the account's allowance for now is used up.
    case limitReached
    /// The account has no credit left, or has reached its spending limit.
    case outOfCredit
    /// The provider does not have the model asked for.
    case modelNotFound
    /// The provider itself failed or is overloaded.
    case providerTrouble
    /// The custom provider's address is not one a key may be sent to.
    case addressRefused
    /// The provider did not answer, or not in a form that could be read.
    case unreachable
    /// A key is saved for the provider, but this device would not give it up, as while it is locked. Nothing is
    /// sent in that case: not without the key either.
    case keyUnreadable
}

/// What the user typed for a cloud provider could not be saved.
public enum CloudProviderError: Error, Sendable, Equatable {
    /// The key is empty or has a space or a line break in it.
    case invalidKey
    /// The address is not one that can be read as an address.
    case invalidAddress
    /// The address is plain HTTP to somewhere other than the user's own machine or network.
    case addressRefused
    /// The custom provider was given no name.
    case missingName
}
