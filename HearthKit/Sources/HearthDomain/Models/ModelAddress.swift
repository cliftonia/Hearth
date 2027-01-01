import Foundation

/// Where a model is found, read from its identifier and written back into one. It is the one place that knows how
/// the identifier of a cloud provider's model is put together.
///
/// A model on the user's server keeps the name the server gives it. A provider's model is written
/// `provider::name`, as in `openai::gpt-x` or `openrouter::vendor/model`: no server's name for a model has two
/// colons together, so the two cannot be mistaken. The identifier is saved with a chat and synced as it stands.
public struct ModelAddress: Sendable, Equatable {
    public enum SourceKind: Sendable, Equatable {
        /// The user's own chat server.
        case server
        case provider(CloudProviderKind)
        /// A provider this version of the app does not know, as in a chat synced from a newer one.
        case unknownProvider(String)
    }

    private static let separator = "::"

    public let source: SourceKind
    /// The model's name as its source knows it.
    public let name: String

    /// A model of a cloud provider's.
    public init(provider: CloudProviderKind, name: String) {
        self.source = .provider(provider)
        self.name = name
    }

    /// Reads an identifier. Whatever is not plainly a provider's is the server's.
    public init(id: ChatModel.ID) {
        let text = id.rawValue
        guard let range = text.range(of: Self.separator) else {
            self.source = .server
            self.name = text
            return
        }
        let prefix = String(text[..<range.lowerBound])
        let rest = String(text[range.upperBound...])
        let isProviderLike = !prefix.isEmpty && !rest.isEmpty && prefix.allSatisfy { $0.isASCII && $0.isLowercase }
        guard isProviderLike else {
            self.source = .server
            self.name = text
            return
        }
        self.source = CloudProviderKind(rawValue: prefix).map(SourceKind.provider) ?? .unknownProvider(prefix)
        self.name = rest
    }

    /// The identifier the model is saved and chosen by.
    public var id: ChatModel.ID {
        switch source {
        case .server:
            ChatModel.ID(name)
        case .provider(let provider):
            ChatModel.ID(provider.rawValue + Self.separator + name)
        case .unknownProvider(let prefix):
            ChatModel.ID(prefix + Self.separator + name)
        }
    }

    /// The provider, when the model is one's.
    public var provider: CloudProviderKind? {
        if case .provider(let provider) = source {
            return provider
        }
        return nil
    }
}

public extension ChatModel {
    /// The cloud provider the model is reached at; `nil` for a model on the user's server.
    var provider: CloudProviderKind? {
        ModelAddress(id: id).provider
    }

    /// Whether the model is on the user's own chat server, whether the server runs it or passes it on.
    var isOnServer: Bool {
        ModelAddress(id: id).source == .server
    }
}
