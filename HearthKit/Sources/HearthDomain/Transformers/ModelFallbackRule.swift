import Foundation

/// Decides which model a chat is held with when none is chosen, or the one chosen is no longer listed.
///
/// A chat is never moved by itself to somewhere its words have not been before. A model that is wanted and
/// missing, whether it was the server's (the server is down) or a cloud provider's (the provider was removed),
/// gives way only to a model on the user's own server; when the server lists none, no model is chosen, and the
/// screen says so. A cloud provider's model is chosen only when it is the very model that is wanted, or when the
/// user has no chat server and has never chosen a model at all.
///
/// A chat that has messages and no model, as one brought in from elsewhere or synced without one, was held with
/// none the app knows of: neither the default nor the model on screen is its own, and it is given only a model
/// on the user's own server.
public enum ModelFallbackRule {
    /// The models there are to choose from, and where they are.
    public struct Offer: Sendable, Equatable {
        /// The models on the user's own chat server, in the order they are listed.
        public let serverModels: [ChatModel]
        /// The cloud providers' models, in the order they are listed.
        public let cloudModels: [ChatModel]
        /// Whether the user has given a chat server's address.
        public let isServerConfigured: Bool

        public init(serverModels: [ChatModel], cloudModels: [ChatModel], isServerConfigured: Bool) {
            self.serverModels = serverModels
            self.cloudModels = cloudModels
            self.isServerConfigured = isServerConfigured
        }
    }

    /// The model to hold the chat with; `nil` when there is none it may be held with.
    ///
    /// - Parameters:
    ///   - chatID: The model the chat was last held with, if it has one.
    ///   - defaultID: The model the user chose as the default.
    ///   - current: The model chosen on screen at this moment, kept if the chat's own is gone and it is the server's.
    ///   - hasMessages: Whether anything has been said in the chat. One that has messages and no model is given
    ///     only a model on the user's own server.
    ///   - offer: The models there are.
    public static func model(
        chatID: ChatModel.ID?,
        defaultID: ChatModel.ID?,
        current: ChatModel? = nil,
        hasMessages: Bool = false,
        offer: Offer
    ) -> ChatModel? {
        if chatID == nil, hasMessages {
            return serverModel(current: current, defaultID: defaultID, offer: offer)
        }
        let listed = offer.serverModels + offer.cloudModels
        // What is wanted is the chat's own model, and for a chat that has none the default.
        guard let wantedID = chatID ?? defaultID else {
            return offer.serverModels.first ?? (offer.isServerConfigured ? nil : offer.cloudModels.first)
        }
        if let wanted = listed.first(where: { $0.id == wantedID }) {
            return wanted
        }
        // The wanted model is gone: only the user's own server may stand in for it.
        return serverModel(current: current, defaultID: defaultID, offer: offer)
    }

    /// The model on the user's own server that stands in: the one on screen if it is the server's, else the
    /// default if it is, else the first the server lists; `nil` when it lists none.
    private static func serverModel(current: ChatModel?, defaultID: ChatModel.ID?, offer: Offer) -> ChatModel? {
        let preferred = [current?.id, defaultID].compactMap(\.self)
        return preferred.lazy.compactMap { id in offer.serverModels.first { $0.id == id } }.first ?? offer.serverModels.first
    }
}
