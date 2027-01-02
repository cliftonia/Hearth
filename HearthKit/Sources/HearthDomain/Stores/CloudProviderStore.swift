import Foundation
import HearthCore
import HearthData
import Observation
import os

/// How one cloud provider stands: whether it has a key, the models it listed, and why the last asking failed.
public struct CloudProviderStatus: Sendable, Equatable {
    /// The last characters of the saved key, by which the user can tell it; empty for a short key, of which
    /// nothing is shown; `nil` when no key is saved. The key itself is never held here.
    public var keyHint: String?
    /// The models the provider last listed, kept while the app runs.
    public var models: [ChatModel] = []
    /// Why the last asking for its models failed, if it did.
    public var failure: ChatError?
    public var isLoading = false
    /// Whether the provider has answered since it was set up.
    public var hasAnswered = false
}

/// The cloud providers the user has set up, and the models each offers, shared by the chat and the settings.
@MainActor
@Observable
public final class CloudProviderStore {
    public private(set) var statuses: [CloudProviderKind: CloudProviderStatus] = [:]
    /// The custom provider's name and address; `nil` when none is set up.
    public private(set) var custom: CustomProvider?

    private let provider: CloudProviderDataProvider
    /// Counts the changes to each provider's key or address, so that an answer to an asking made before a change
    /// is told apart and dropped.
    @ObservationIgnored private var changeCounts: [CloudProviderKind: Int] = [:]
    private let logger = Logger(for: CloudProviderStore.self)

    /// Looks at once which providers have a key saved. In an app that has just been installed, keys an earlier
    /// install left in the Keychain are forgotten first.
    public init(provider: CloudProviderDataProvider) {
        self.provider = provider
        self.custom = provider.loadCustom()
        for kind in CloudProviderKind.allCases {
            statuses[kind] = CloudProviderStatus()
        }
        rereadKeys()
    }

    /// Reads again which providers have a key saved, as the app comes to the front: the Keychain gives nothing up
    /// while the device is locked, as when the app was started in the background, and a key not read then is
    /// there to read now. A key that cannot be read is said to be so (`CloudFailureKind.keyUnreadable`), and is
    /// not taken for no key. What the providers listed is kept.
    ///
    /// - Returns: Whether any provider's key was found to have come or gone, or can now be read where it could not.
    @discardableResult
    public func rereadKeys() -> Bool {
        forgetKeysOfEarlierInstall()
        var isChanged = false
        for kind in CloudProviderKind.allCases {
            do {
                let hint = try provider.keys.read(kind)?.hint
                let wasUnreadable = statuses[kind]?.failure == .cloud(.keyUnreadable)
                isChanged = isChanged || wasUnreadable || (hint == nil) != (statuses[kind]?.keyHint == nil)
                statuses[kind]?.keyHint = hint
                if wasUnreadable {
                    statuses[kind]?.failure = nil
                }
            } catch {
                // Never the key, nor what the Keychain said of it.
                logger.error("Reading a cloud provider's key failed: \(kind.rawValue, privacy: .public)")
                statuses[kind]?.failure = .cloud(.keyUnreadable)
            }
        }
        return isChanged
    }

    /// In an app that has just been installed, forgets every key found in the Keychain, which outlives the app
    /// and so may hold those of an install since deleted. If one cannot be forgotten now, it is tried again the
    /// next time the keys are read.
    private func forgetKeysOfEarlierInstall() {
        guard provider.install.isFresh() else {
            return
        }
        do {
            try provider.keys.removeAll()
            provider.install.settle()
        } catch {
            logger.error("Forgetting the keys of an earlier install failed")
        }
    }

    /// Every provider's models, in the order the providers are listed.
    public var models: [ChatModel] {
        CloudProviderKind.allCases.flatMap { statuses[$0]?.models ?? [] }
    }

    public func status(of kind: CloudProviderKind) -> CloudProviderStatus {
        statuses[kind] ?? CloudProviderStatus()
    }

    /// Whether there is enough to ask the provider anything: a key, or for the custom provider an address.
    public func isSetUp(_ kind: CloudProviderKind) -> Bool {
        kind == .custom ? custom != nil : status(of: kind).keyHint != nil
    }

    /// Whether any provider is set up.
    public var hasProvider: Bool {
        CloudProviderKind.allCases.contains(where: isSetUp)
    }

    /// Who must be agreed to before the model is sent anything; `nil` when nobody must, or they have been already.
    public func consentNeeded(for model: ChatModel) -> CloudRecipientKind? {
        CloudRecipientKind(of: model).flatMap { provider.consent.isGiven($0) ? nil : $0 }
    }

    /// The user agrees to have chats sent to the recipient, until its key is removed or everything is erased.
    public func allow(_ recipient: CloudRecipientKind) {
        provider.consent.give(recipient)
    }

    /// Asks every provider that is set up for its models, all at once.
    ///
    /// - Parameter onlyMissing: Leaves alone the providers that have answered already, as when the chat asks:
    ///   the lists are asked for afresh only when the settings are opened or the user asks.
    public func refresh(onlyMissing: Bool = false) async {
        await withTaskGroup(of: Void.self) { group in
            for kind in CloudProviderKind.allCases where isSetUp(kind) && !(onlyMissing && status(of: kind).hasAnswered) {
                group.addTask { await self.refresh(kind) }
            }
        }
    }

    /// Asks one provider for its models. A failure is kept for the settings to show and the list kept as it was.
    public func refresh(_ kind: CloudProviderKind) async {
        guard isSetUp(kind) else {
            return
        }
        let asking = changeCounts[kind, default: 0]
        statuses[kind]?.isLoading = true
        let answer: Result<[ChatModel], any Error>
        do {
            answer = .success(try await provider.transport(kind).fetchModels(try provider.endpoint(for: kind)))
        } catch {
            answer = .failure(error)
        }
        // The key or the address was changed meanwhile: this answer is about one no longer kept.
        guard asking == changeCounts[kind, default: 0] else {
            return
        }
        statuses[kind]?.isLoading = false
        switch answer {
        case .success(let models):
            statuses[kind]?.models = models
            statuses[kind]?.failure = nil
            statuses[kind]?.hasAnswered = true
        case .failure(is CancellationError):
            break
        case .failure(let error):
            statuses[kind]?.failure = (error as? ChatError) ?? .cloud(.unreachable)
            // Never the key, nor what the provider said of it.
            logger.error("Asking a cloud provider for its models failed: \(kind.rawValue, privacy: .public)")
        }
    }

    /// Keeps the provider's key on this device, replacing any kept before, and forgets what was learned with the
    /// earlier one. A key that is empty or has a space in it is refused; a failure to keep it is thrown.
    public func saveKey(_ text: String, for kind: CloudProviderKind) throws {
        guard let key = APIKey(text) else {
            throw CloudProviderError.invalidKey
        }
        try provider.keys.write(kind, key)
        forget(kind)
        statuses[kind]?.keyHint = key.hint
    }

    /// Forgets the provider's key and its models. A failure to forget it is thrown.
    public func removeKey(for kind: CloudProviderKind) throws {
        try provider.keys.remove(kind)
        provider.consent.withdraw(.provider(kind))
        forget(kind)
    }

    /// Sets up the custom provider, or changes its name or address, and keeps the key typed with them, if one was.
    ///
    /// Everything typed is looked at before anything is kept, so that a key that is refused does not leave the
    /// name and address saved without it. The address must be HTTPS, unless it is the user's own machine or
    /// network. A change of address forgets the key saved for the old one, so that it is never sent to the new;
    /// so does setting the provider up where there was none, since a key found then was saved for an address no
    /// longer known.
    ///
    /// - Parameter key: The key as typed; `nil` when none was, which keeps the one saved for the same address.
    public func saveCustom(name: String, address: String, key: String? = nil) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = CustomProvider(name: name, address: address.trimmingCharacters(in: .whitespacesAndNewlines))
        let typed = key.flatMap(APIKey.init)
        guard key == nil || typed != nil else {
            throw CloudProviderError.invalidKey
        }
        guard !name.isEmpty else {
            throw CloudProviderError.missingName
        }
        guard let url = candidate.url else {
            throw CloudProviderError.invalidAddress
        }
        guard CloudAddressPolicy.verdict(for: url) != .refused else {
            throw CloudProviderError.addressRefused
        }
        let previous = custom?.url
        if previous == nil || previous?.host() != url.host() || previous?.scheme != url.scheme || previous?.port != url.port {
            try provider.keys.remove(.custom)
            // What was agreed to was the old address.
            provider.consent.withdraw(.provider(.custom))
            statuses[.custom]?.keyHint = nil
        }
        if let typed {
            try provider.keys.write(.custom, typed)
            statuses[.custom]?.keyHint = typed.hint
        }
        let hint = status(of: .custom).keyHint
        provider.saveCustom(candidate)
        custom = candidate
        forget(.custom)
        statuses[.custom]?.keyHint = hint
    }

    /// Forgets the custom provider: its name, its address, its key and its models.
    public func removeCustom() throws {
        try provider.keys.remove(.custom)
        provider.consent.withdraw(.provider(.custom))
        provider.saveCustom(nil)
        custom = nil
        forget(.custom)
    }

    /// Forgets every key and the custom provider, as when everything is erased. Whatever can be forgotten is, even
    /// if a key cannot; that failure is thrown afterwards.
    public func reset() throws {
        provider.consent.withdrawAll()
        provider.saveCustom(nil)
        custom = nil
        defer { CloudProviderKind.allCases.forEach(forget) }
        try provider.keys.removeAll()
    }

    /// Whether the address, as typed for the custom provider, would be reached without encryption.
    public static func isPlain(address: String) -> Bool {
        CustomProvider(name: "", address: address).url.map { CloudAddressPolicy.verdict(for: $0) == .plainLocal } ?? false
    }

    private func forget(_ kind: CloudProviderKind) {
        // An asking still under way was made with what is now gone: it no longer counts, and its answer is dropped.
        changeCounts[kind, default: 0] += 1
        statuses[kind] = CloudProviderStatus()
    }
}
