import Foundation
import HearthCore
import HearthData
import os

/// What the domain needs of the cloud providers: where their keys are kept, what the user has set up as the
/// custom one, and the transport each is reached by.
public struct CloudProviderDataProvider: Sendable {
    public let keys: CloudKeyVault
    /// The custom provider's name and address; `nil` when the user has set none up.
    public let loadCustom: @Sendable () -> CustomProvider?
    /// Keeps the custom provider's name and address, or forgets them when given `nil`.
    public let saveCustom: @Sendable (CustomProvider?) -> Void
    public let transport: @Sendable (CloudProviderKind) -> ChatTransport
    /// Tells whether the keys in the vault were saved by this install of the app.
    public let install: CloudInstallMarker
    /// Whom the user has agreed to have chats sent to.
    public let consent: CloudConsent

    public init(
        keys: CloudKeyVault,
        loadCustom: @escaping @Sendable () -> CustomProvider?,
        saveCustom: @escaping @Sendable (CustomProvider?) -> Void,
        transport: @escaping @Sendable (CloudProviderKind) -> ChatTransport,
        install: CloudInstallMarker = .settled,
        consent: CloudConsent = .inMemory()
    ) {
        self.keys = keys
        self.loadCustom = loadCustom
        self.saveCustom = saveCustom
        self.transport = transport
        self.install = install
        self.consent = consent
    }

    /// Where the provider is reached and the key it is sent. Thrown as `ChatError.cloud` when the provider is not
    /// set up, when its key is saved but cannot be read, or when the custom provider's address is not one a key
    /// may be sent to. The custom provider may have no key; the others must.
    public func endpoint(for provider: CloudProviderKind) throws -> ChatEndpoint {
        let key: APIKey?
        do {
            key = try keys.read(provider)
        } catch {
            // A key that cannot be read is not the same as none: a request is never sent without one that is saved.
            throw ChatError.cloud(.keyUnreadable)
        }
        switch provider {
        case .custom:
            guard let url = loadCustom()?.url else {
                throw ChatError.cloud(.notSetUp)
            }
            guard CloudAddressPolicy.verdict(for: url) != .refused else {
                throw ChatError.cloud(.addressRefused)
            }
            return ChatEndpoint(baseURL: url, key: key)
        case .openAI, .gemini, .openRouter, .anthropic:
            guard let url = provider.fixedURL, let key else {
                throw ChatError.cloud(.notSetUp)
            }
            return ChatEndpoint(baseURL: url, key: key)
        }
    }
}

/// Tells an app that has just been installed from one that has run before. The Keychain outlives the app: a key
/// saved before the app was deleted is still there when it is installed again, and is not this install's to use.
public struct CloudInstallMarker: Sendable {
    /// Whether this install has not yet looked at the keys.
    public let isFresh: @Sendable () -> Bool
    /// Records that it has, once the keys of an earlier install are gone.
    public let settle: @Sendable () -> Void

    public init(isFresh: @escaping @Sendable () -> Bool, settle: @escaping @Sendable () -> Void) {
        self.isFresh = isFresh
        self.settle = settle
    }

    /// An install that has run before: for tests, and for a store that keeps nothing.
    public static var settled: CloudInstallMarker {
        CloudInstallMarker(isFresh: { false }, settle: {})
    }

    /// A mark in the user defaults, which are deleted with the app as the Keychain is not.
    public static func live(userDefaults: @escaping @Sendable () -> UserDefaults = { .standard }) -> CloudInstallMarker {
        let key = "cloudProviders.keysAreThisInstalls"
        return CloudInstallMarker(isFresh: { !userDefaults().bool(forKey: key) }, settle: { userDefaults().set(true, forKey: key) })
    }
}

public extension CloudProviderDataProvider {
    /// The keys in the Keychain, the custom provider's name and address in the user defaults, and the providers
    /// themselves.
    static func live() -> CloudProviderDataProvider {
        let customKey = "cloudProviders.custom"
        let transports: [CloudProviderKind: ChatTransport] = [
            .openAI: .openAICompatible(.openAI), .gemini: .openAICompatible(.gemini), .openRouter: .openAICompatible(.openRouter),
            .anthropic: .anthropic(), .custom: .openAICompatible(.custom)
        ]
        return CloudProviderDataProvider(
            keys: .live(),
            loadCustom: {
                UserDefaults.standard.data(forKey: customKey).flatMap { try? JSONDecoder().decode(CustomProvider.self, from: $0) }
            },
            saveCustom: { custom in
                if let custom, let data = try? JSONEncoder().encode(custom) {
                    UserDefaults.standard.set(data, forKey: customKey)
                } else {
                    UserDefaults.standard.removeObject(forKey: customKey)
                }
            },
            transport: { transports[$0] ?? .openAICompatible($0) },
            install: .live(),
            consent: .live()
        )
    }

    /// Keys and a custom provider held in memory only, with the given transport for every provider: for tests, and
    /// for a store that is to do nothing.
    static func inMemory(custom: CustomProvider? = nil, transport: ChatTransport = .unavailable) -> CloudProviderDataProvider {
        let kept = OSAllocatedUnfairLock<CustomProvider?>(initialState: custom)
        return CloudProviderDataProvider(
            keys: .inMemory(),
            loadCustom: { kept.withLock { $0 } },
            saveCustom: { custom in kept.withLock { $0 = custom } },
            transport: { _ in transport }
        )
    }
}

public extension ChatTransport {
    /// A transport that reaches nothing.
    static var unavailable: ChatTransport {
        ChatTransport(
            fetchModels: { _ in throw ChatError.cloud(.unreachable) },
            streamChat: { _, _ in failing(ChatError.cloud(.unreachable)) },
            complete: { _, _ in throw ChatError.cloud(.unreachable) }
        )
    }
}
