import Foundation

/// Decides which model the short requests beside a chat are sent to: its title, its follow-up questions, the
/// summary of its older turns, what is learned from it, and the tidying of memories.
///
/// They are sent to the chat's own model, with one exception. A chat held with a cloud provider's model, on a
/// device that also has a chat server, sends them to the server instead: they are the app's doing, not the
/// user's, and so stay on the user's own machine where there is one. Only with no server at all do they go to the
/// provider, as the settings say.
public enum SideRequestRule {
    /// The model for a side request; `nil` when it is to go to the server and the server has no model for it,
    /// in which case the request is not made.
    ///
    /// Of the server's models, one the server runs itself comes before one it passes on to a remote host, even
    /// if the latter is the user's default: the request is to stay on the user's own machine if it can.
    ///
    /// - Parameters:
    ///   - chatModel: The model the chat is held with.
    ///   - isServerConfigured: Whether the user has given a chat server's address.
    ///   - serverModels: The models the server offers.
    ///   - defaultID: The model the user chose as the default, preferred among those of its kind.
    public static func model(
        for chatModel: ChatModel,
        isServerConfigured: Bool,
        serverModels: [ChatModel],
        defaultID: ChatModel.ID?
    ) -> ChatModel? {
        guard !chatModel.isOnServer, isServerConfigured else {
            return chatModel
        }
        let own = serverModels.filter { !$0.isCloud }
        return own.first { $0.id == defaultID } ?? own.first ?? serverModels.first { $0.id == defaultID } ?? serverModels.first
    }
}
