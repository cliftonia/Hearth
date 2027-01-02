import Foundation
import HearthCore

/// A model the server can chat with.
public struct ChatModel: Identifiable, Hashable, Codable, Sendable {
    public typealias ID = Tagged<ChatModel, String>

    public let id: ID
    /// Whether the server passes the chat on to a remote host rather than running the model itself.
    public let isCloud: Bool
    /// How many parameters the model has, in the server's own words.
    public let parameterSize: String?
    /// Whether the model can reason before it replies.
    public let canThink: Bool
    /// Whether the model accepts images.
    public let canSee: Bool
    /// Whether the model can call tools, and so decide for itself when to search the web.
    public let canUseTools: Bool
    /// Whether its source did not say if the model accepts pictures, as a service that lists its models by name
    /// alone does not. Pictures may still be sent to such a model, but no screen claims that it sees them.
    public private(set) var isUndescribed = false

    /// What is written when a model is saved: what it can do, and not that nothing was said of it.
    private enum CodingKeys: String, CodingKey {
        case id, isCloud, parameterSize, canThink, canSee, canUseTools
    }

    public init(
        id: ID,
        isCloud: Bool = false,
        parameterSize: String? = nil,
        canThink: Bool = false,
        canSee: Bool = false,
        canUseTools: Bool = false
    ) {
        self.id = id
        self.isCloud = isCloud
        self.parameterSize = parameterSize
        self.canThink = canThink
        self.canSee = canSee
        self.canUseTools = canUseTools
    }

    /// A model of which its source did not say whether it accepts pictures, often because it said nothing but the
    /// name. It is taken to accept them, since many do and a refusal is the service's to give, and no claim is
    /// made that it sees them.
    ///
    /// - Parameters:
    ///   - canThink: Whether the model can reason, where its source said that much.
    ///   - canUseTools: Whether it can call tools, where that much is known of it.
    public static func undescribed(id: ID, canThink: Bool = false, canUseTools: Bool = false) -> ChatModel {
        var model = ChatModel(id: id, canThink: canThink, canSee: true, canUseTools: canUseTools)
        model.isUndescribed = true
        return model
    }

    /// Whether a picker says of the model that it sees pictures: only where its source said so.
    public var isKnownToSee: Bool {
        canSee && !isUndescribed
    }

    /// The name without the tags that say nothing to a reader, such as `:latest`, and without the provider it is
    /// reached at.
    public var displayName: String {
        var name = ModelAddress(id: id).name
        for suffix in [":latest", ":cloud"] where name.hasSuffix(suffix) {
            name.removeLast(suffix.count)
        }
        return name.split(separator: "/").last.map(String.init) ?? name
    }
}
