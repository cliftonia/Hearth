import Foundation
import os

/// Someone other than the user's own server that a chat's words go to when a cloud model answers.
public enum CloudRecipientKind: Hashable, Sendable {
    /// The service behind the cloud models the user's own server passes on.
    case serverCloud
    case provider(CloudProviderKind)

    /// Who a request to the model is read by; `nil` for a model that runs on the user's own server.
    public init?(of model: ChatModel) {
        switch ModelAddress(id: model.id).source {
        case .server:
            guard model.isCloud else {
                return nil
            }
            self = .serverCloud
        case .provider(let provider):
            self = .provider(provider)
        case .unknownProvider:
            return nil
        }
    }

    var savedName: String {
        switch self {
        case .serverCloud:
            "server-cloud"
        case .provider(let provider):
            "provider." + provider.rawValue
        }
    }
}

/// Which recipients the user has agreed to have chats sent to. Nothing is sent to one before (`ChatRouter`).
public struct CloudConsent: Sendable {
    public let isGiven: @Sendable (CloudRecipientKind) -> Bool
    public let give: @Sendable (CloudRecipientKind) -> Void
    public let withdraw: @Sendable (CloudRecipientKind) -> Void
    public let withdrawAll: @Sendable () -> Void

    public init(
        isGiven: @escaping @Sendable (CloudRecipientKind) -> Bool,
        give: @escaping @Sendable (CloudRecipientKind) -> Void,
        withdraw: @escaping @Sendable (CloudRecipientKind) -> Void,
        withdrawAll: @escaping @Sendable () -> Void
    ) {
        self.isGiven = isGiven
        self.give = give
        self.withdraw = withdraw
        self.withdrawAll = withdrawAll
    }

    /// Kept in the user defaults, and so on this device only.
    public static func live(userDefaults: @escaping @Sendable () -> UserDefaults = { .standard }) -> CloudConsent {
        let key = "cloudConsent.given"
        let given: @Sendable () -> [String] = { userDefaults().stringArray(forKey: key) ?? [] }
        return CloudConsent(
            isGiven: { given().contains($0.savedName) },
            give: { recipient in userDefaults().set(given().filter { $0 != recipient.savedName } + [recipient.savedName], forKey: key) },
            withdraw: { recipient in userDefaults().set(given().filter { $0 != recipient.savedName }, forKey: key) },
            withdrawAll: { userDefaults().removeObject(forKey: key) }
        )
    }

    /// Held in memory only, starting with the given recipients agreed to: for tests and sample data.
    public static func inMemory(_ recipients: Set<CloudRecipientKind> = .everyone) -> CloudConsent {
        let given = OSAllocatedUnfairLock(initialState: recipients)
        return CloudConsent(
            isGiven: { recipient in given.withLock { $0.contains(recipient) } },
            give: { recipient in given.withLock { _ = $0.insert(recipient) } },
            withdraw: { recipient in given.withLock { _ = $0.remove(recipient) } },
            withdrawAll: { given.withLock { $0 = [] } }
        )
    }
}

public extension Set<CloudRecipientKind> {
    static var everyone: Set<CloudRecipientKind> {
        Set(CloudProviderKind.allCases.map(CloudRecipientKind.provider) + [.serverCloud])
    }
}
