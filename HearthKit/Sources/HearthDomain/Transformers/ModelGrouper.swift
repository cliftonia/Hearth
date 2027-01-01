import Foundation

/// The models of one source, as a model picker lists them together.
public struct ModelGroup: Identifiable, Sendable, Equatable {
    public enum SourceKind: Hashable, Sendable {
        /// Run by the user's own server.
        case local
        /// Passed on by the user's server to a remote host.
        case serverCloud
        /// Reached at a cloud provider with the user's own key.
        case provider(CloudProviderKind)
    }

    public let source: SourceKind
    public let models: [ChatModel]

    public var id: SourceKind { source }

    public init(source: SourceKind, models: [ChatModel]) {
        self.source = source
        self.models = models
    }
}

public extension ModelGroup.SourceKind {
    /// The source the model belongs to. A model of a provider this version does not know is listed with those the
    /// server passes on, though no list ever holds one.
    init(of model: ChatModel) {
        if let provider = model.provider {
            self = .provider(provider)
        } else {
            self = model.isOnServer && !model.isCloud ? .local : .serverCloud
        }
    }
}

/// Sorts models into the groups a picker shows: the server's own, those the server passes on, then one group for
/// each cloud provider, in the order the providers are listed. A source with no models has no group.
public enum ModelGrouper {
    public static func groups(of models: [ChatModel]) -> [ModelGroup] {
        let server = models.filter(\.isOnServer)
        let sources: [(ModelGroup.SourceKind, [ChatModel])] = [
            (.local, server.filter { !$0.isCloud }),
            (.serverCloud, server.filter(\.isCloud))
        ] + CloudProviderKind.allCases.map { provider in
            (.provider(provider), models.filter { $0.provider == provider })
        }
        return sources.filter { !$0.1.isEmpty }.map(ModelGroup.init(source:models:))
    }
}
