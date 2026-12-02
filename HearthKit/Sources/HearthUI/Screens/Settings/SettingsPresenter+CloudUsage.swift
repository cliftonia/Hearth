import Foundation
import HearthDomain

/// What is said beneath the key for the cloud plan, for the page to put into words.
enum CloudKeyStatusKind: Hashable {
    /// Nothing to say: no key is saved, or the service has not been asked with it yet.
    case idle
    case checking
    /// The service answered, so the key works.
    case works
    /// The key could not be kept or forgotten on this device.
    case saveFailed
    /// The service was asked with the key and did not answer as hoped.
    case failed(CloudUsageError)
}

// The key that lets the app ask how much of the cloud plan is used. It is typed or pasted by the user, kept in the
// Keychain, and never read back into the page.
extension SettingsPresenter {
    /// How the cloud plan's store stands, as far as the key's status line needs to know.
    struct CloudKeyState {
        let hasKey: Bool
        let isLoading: Bool
        let failure: CloudUsageError?
        let hasUsage: Bool
    }

    var cloudUsageStore: CloudUsageStore { dependencies.cloudUsageStore }

    /// What is said beneath the key at this moment.
    var cloudKeyStatus: CloudKeyStatusKind {
        let store = cloudUsageStore
        return Self.cloudKeyStatus(
            hasSaveFailed: viewModel.cloudKeyError != nil,
            state: CloudKeyState(hasKey: store.hasKey, isLoading: store.isLoading, failure: store.failure, hasUsage: store.usage != nil)
        )
    }

    /// What is said beneath the key: that saving failed, that the service refused the key, or that it works.
    static func cloudKeyStatus(hasSaveFailed: Bool, state: CloudKeyState) -> CloudKeyStatusKind {
        if hasSaveFailed {
            return .saveFailed
        }
        guard state.hasKey else {
            return .idle
        }
        if state.isLoading {
            return .checking
        }
        if let failure = state.failure {
            return .failed(failure)
        }
        return state.hasUsage ? .works : .idle
    }

    /// Empties the form. The key is never read into the page, and one half typed earlier is not kept.
    func loadCloudKeyAction() {
        viewModel.cloudKeyDraft = ""
        viewModel.cloudKeyError = nil
    }

    /// Keeps the typed key in the Keychain, empties the field, and asks the service with it at once so that a wrong
    /// key is told of.
    func saveCloudKeyAction() async {
        let typed = viewModel.cloudKeyDraft
        guard !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        guard keepCloudKey({ try cloudUsageStore.saveKey(typed) }) else {
            return
        }
        await cloudUsageStore.refresh(byUser: true)
        announceCloudKeyStatus()
    }

    /// Forgets the saved key and what was learned with it.
    func removeCloudKeyAction() {
        keepCloudKey { try cloudUsageStore.removeKey() }
    }

    /// Keeps or forgets the key through `change`, then empties the field. Returns whether that was done.
    @discardableResult
    private func keepCloudKey(_ change: () throws -> Void) -> Bool {
        do {
            try change()
            viewModel.cloudKeyDraft = ""
            viewModel.cloudKeyError = nil
            return true
        } catch {
            // Never the key itself, nor what the Keychain said about it.
            logger.error("Keeping the cloud usage key failed")
            viewModel.cloudKeyError = Strings.cloudKeyFailed
            dependencies.announce(Strings.cloudKeyFailed)
            return false
        }
    }

    /// Says to VoiceOver how the asking with a newly saved key went.
    private func announceCloudKeyStatus() {
        switch cloudKeyStatus {
        case .works:
            dependencies.announce(Strings.cloudKeyWorks)
        case .failed(let failure):
            dependencies.announce(failure.words)
        case .idle, .checking, .saveFailed:
            break
        }
    }
}
