import Foundation

/// Why the chat server could not be used, in terms a screen can explain.
public enum ChatError: Error, Sendable, Equatable {
    /// No usable address has been given for the chat server.
    case serverNotConfigured
    /// There is no model to chat with.
    case noModelSelected
    /// The server did not answer, or not in a form that could be read.
    case unreachable
    /// The server answered with an error of its own.
    case server(message: String)
    /// The model is not on the user's own server, and they have not agreed to have chats sent where it is.
    case consentNeeded
    /// A cloud provider could not be used, for a reason the app can put in its own words.
    case cloud(CloudFailureKind)
}

/// When the web is searched during a turn.
public enum SearchModeKind: Sendable, Equatable {
    /// Never.
    case off
    /// Once, before the model replies, for the user's latest message.
    case always
    /// Whenever the model asks, for whatever it asks. Needs a model that can call tools.
    case automatic
}
