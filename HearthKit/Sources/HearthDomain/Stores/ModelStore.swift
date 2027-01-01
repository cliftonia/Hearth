import Foundation
import Observation

/// Whether the chat server answered the last time it was asked for its models.
public enum ServerReachability: Sendable, Equatable {
    /// Not asked yet, or there is no address to ask.
    case unknown
    case reachable
    case unreachable
}

/// The models there are to chat with, shared by the chat, the sidebar and the settings: those the server offers,
/// and after them those of the cloud providers the user has set up.
@MainActor
@Observable
public final class ModelStore {
    /// The models on the user's own chat server.
    public private(set) var serverModels: [ChatModel] = []
    public private(set) var reachability: ServerReachability = .unknown
    /// The cloud providers, whose models are listed after the server's.
    public let cloud: CloudProviderStore

    private let fetchModels: @Sendable (URL) async throws -> [ChatModel]

    /// - Parameter cloud: The cloud providers; left out, there are none.
    public init(fetchModels: @escaping @Sendable (URL) async throws -> [ChatModel], cloud: CloudProviderStore? = nil) {
        self.fetchModels = fetchModels
        self.cloud = cloud ?? CloudProviderStore(provider: .inMemory())
    }

    /// Every model there is to choose from.
    public var models: [ChatModel] {
        serverModels + cloud.models
    }

    /// Asks the server for its models, listing those it runs itself first and each group by name. Cloud providers
    /// that have not yet listed theirs are asked at the same time; their failures are theirs to show and are not
    /// thrown. Without a server address `ChatError.serverNotConfigured` is thrown, once the providers have answered.
    ///
    /// - Parameter onServerAnswered: Told once the server has answered or failed to, which may be long before the
    ///   slowest provider has: its models are there to choose from already.
    public func refresh(settings: ServerSettings, onServerAnswered: () -> Void = {}) async throws {
        async let cloudAnswered: Void = cloud.refresh(onlyMissing: true)
        let outcome: Result<Void, any Error>
        do {
            try await refreshServer(settings: settings)
            outcome = .success(())
        } catch {
            outcome = .failure(error)
        }
        onServerAnswered()
        await cloudAnswered
        try outcome.get()
    }

    private func refreshServer(settings: ServerSettings) async throws {
        guard let baseURL = settings.ollamaURL else {
            serverModels = []
            reachability = .unknown
            throw ChatError.serverNotConfigured
        }
        do {
            serverModels = try await fetchModels(baseURL).sorted { lhs, rhs in
                (lhs.isCloud ? 1 : 0, lhs.displayName) < (rhs.isCloud ? 1 : 0, rhs.displayName)
            }
            reachability = .reachable
        } catch {
            reachability = .unreachable
            throw ChatError.remapping(error)
        }
    }

    public func model(for id: ChatModel.ID?) -> ChatModel? {
        models.first { $0.id == id }
    }
}
