import Foundation
import HearthDomain

// The cloud providers the user reaches with keys of their own. A key is typed or pasted, kept in the Keychain, and
// never read back into the page: once saved, only its last characters are shown.
extension SettingsPresenter {
    var cloudProviderStore: CloudProviderStore { dependencies.modelStore.cloud }

    /// What the provider is called: its own name, or for the custom one the name the user gave it.
    func cloudProviderName(_ kind: CloudProviderKind) -> String {
        kind.title(custom: cloudProviderStore.custom?.name)
    }

    /// How many providers are set up, for the row that leads to their page.
    var cloudProvidersStatus: String {
        let count = CloudProviderKind.allCases.filter(cloudProviderStore.isSetUp).count
        return count == 0 ? Strings.cloudProvidersNone : Strings.cloudProvidersCount(number: count)
    }

    /// How one provider stands, for its row: "No key", "Key saved ••••abcd", or that it could not be reached.
    func cloudProviderStatus(_ kind: CloudProviderKind) -> String {
        Self.cloudProviderStatus(cloudProviderStore.status(of: kind), isSetUp: cloudProviderStore.isSetUp(kind), isCustom: kind == .custom)
    }

    static func cloudProviderStatus(_ status: CloudProviderStatus, isSetUp: Bool, isCustom: Bool) -> String {
        // A key that is saved but cannot be read is not "No key".
        if status.failure == .cloud(.keyUnreadable) {
            return Strings.cloudProviderKeyUnreadable
        }
        guard isSetUp else {
            return isCustom ? Strings.cloudProviderNotSetUp : Strings.cloudProviderNoKey
        }
        if let failure = status.failure {
            return failure == .cloud(.keyRejected) ? Strings.cloudProviderKeyRejected : Strings.cloudProviderUnreachable
        }
        return savedKeyText(hint: status.keyHint) ?? Strings.cloudProviderKeyless
    }

    /// "Key saved ••••abcd", or "Key saved" alone for a key too short to show any of; `nil` when none is saved.
    static func savedKeyText(hint: String?) -> String? {
        hint.map { $0.isEmpty ? Strings.cloudProviderKeySaved : Strings.cloudProviderKeySaved(hint: $0) }
    }

    /// Why the provider's models could not be listed, to say beneath it; `nil` when they could.
    func cloudProviderFailure(_ kind: CloudProviderKind) -> String? {
        cloudProviderStore.status(of: kind).failure.map { ErrorViewConfiguration(from: $0).message }
    }

    /// Whether the custom provider's address, as typed, would be reached without encryption.
    var isCustomAddressPlain: Bool {
        CloudProviderStore.isPlain(address: viewModel.customProviderAddress)
    }

    /// Asks every provider that is set up for its models afresh, as the settings open and when the page is pulled.
    func refreshCloudProvidersAction() async {
        await cloudProviderStore.refresh()
    }

    /// Empties a provider's page as it opens. The key is never read into it, and one half typed earlier is not kept.
    func openCloudProviderAction(_ kind: CloudProviderKind) {
        viewModel.providerKeyDraft = ""
        viewModel.isReplacingProviderKey = false
        viewModel.providerCheck = .idle
        if kind == .custom {
            viewModel.customProviderName = cloudProviderStore.custom?.name ?? ""
            viewModel.customProviderAddress = cloudProviderStore.custom?.address ?? ""
        }
    }

    /// Keeps what was typed on the provider's page: the key in the Keychain, and for the custom provider its name
    /// and address, with a key only if one was typed. Nothing is kept if any of it is refused. The provider is
    /// then asked for its models at once, so that a wrong key or address is told of.
    func saveCloudProviderAction(_ kind: CloudProviderKind) async {
        let typedKey = viewModel.providerKeyDraft
        let hasTypedKey = !typedKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isChanged = changeCloudProvider {
            if kind == .custom {
                let name = viewModel.customProviderName
                try cloudProviderStore.saveCustom(name: name, address: viewModel.customProviderAddress, key: hasTypedKey ? typedKey : nil)
            } else {
                try cloudProviderStore.saveKey(typedKey, for: kind)
            }
        }
        guard isChanged else {
            return
        }
        await testCloudProviderAction(kind)
        delegate?.settingsPresenterDidChangeChatServer(self)
    }

    /// Forgets the provider's key, and with it the models it listed.
    func removeCloudKeyAction(_ kind: CloudProviderKind) {
        if changeCloudProvider({ try cloudProviderStore.removeKey(for: kind) }) {
            delegate?.settingsPresenterDidChangeChatServer(self)
        }
    }

    /// Forgets the custom provider altogether: its name, its address and its key.
    func removeCustomProviderAction() {
        guard changeCloudProvider({ try cloudProviderStore.removeCustom() }) else {
            return
        }
        viewModel.customProviderName = ""
        viewModel.customProviderAddress = ""
        delegate?.settingsPresenterDidChangeChatServer(self)
    }

    /// Asks the provider for its models and says how that went, aloud too for VoiceOver.
    func testCloudProviderAction(_ kind: CloudProviderKind) async {
        viewModel.providerCheck = .checking
        await cloudProviderStore.refresh(kind)
        let status = cloudProviderStore.status(of: kind)
        if let failure = cloudProviderFailure(kind) {
            viewModel.providerCheck = .failed(failure)
            dependencies.announce(failure)
        } else {
            let words = Strings.cloudProviderWorks(modelCount: status.models.count)
            viewModel.providerCheck = .succeeded(words)
            dependencies.announce(words)
        }
    }

    /// Makes a change to what is kept for a provider, then empties the key's field. A change that cannot be made
    /// is said beneath the page's buttons. Returns whether it was made.
    private func changeCloudProvider(_ change: () throws -> Void) -> Bool {
        do {
            try change()
            viewModel.providerKeyDraft = ""
            viewModel.isReplacingProviderKey = false
            viewModel.providerCheck = .idle
            return true
        } catch {
            // Never the key itself, nor what the Keychain said about it.
            logger.error("Changing a cloud provider failed")
            let words = (error as? CloudProviderError)?.words ?? Strings.cloudKeyFailed
            viewModel.providerCheck = .failed(words)
            dependencies.announce(words)
            return false
        }
    }
}

extension CloudProviderKind {
    /// The provider's name as it is shown. The custom provider goes by the name the user gave it, once it has one.
    func title(custom: String?) -> String {
        switch self {
        case .openAI:
            Strings.cloudProviderOpenAI
        case .gemini:
            Strings.cloudProviderGemini
        case .openRouter:
            Strings.cloudProviderOpenRouter
        case .anthropic:
            Strings.cloudProviderAnthropic
        case .custom:
            custom.flatMap { $0.isEmpty ? nil : $0 } ?? Strings.cloudProviderCustom
        }
    }
}

private extension CloudProviderError {
    var words: String {
        switch self {
        case .invalidKey:
            Strings.cloudProviderInvalidKey
        case .invalidAddress:
            Strings.cloudProviderInvalidAddress
        case .addressRefused:
            Strings.cloudFailureAddressRefused
        case .missingName:
            Strings.cloudProviderMissingName
        }
    }
}

extension ModelGroup.SourceKind {
    /// What a picker calls the group of models from this source.
    func title(custom: String?) -> String {
        switch self {
        case .local:
            Strings.localModels
        case .serverCloud:
            Strings.cloudModels
        case .provider(let provider):
            provider.title(custom: custom)
        }
    }
}
