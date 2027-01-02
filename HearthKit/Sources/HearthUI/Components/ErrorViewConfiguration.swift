import Foundation
import HearthDomain

/// What an error banner shows. The presenter decides what retrying does.
struct ErrorViewConfiguration: Hashable {
    let title: String
    let message: String
    /// The retry button's title, or `nil` when trying again would not help.
    let retryActionLabel: String?

    init(title: String = Strings.errorTitle, message: String, retryActionLabel: String? = Strings.retry) {
        self.title = title
        self.message = message
        self.retryActionLabel = retryActionLabel
    }

    /// The same words with no retry offered, for a failure the banner's retry would not repeat.
    var withoutRetry: ErrorViewConfiguration {
        ErrorViewConfiguration(title: title, message: message, retryActionLabel: nil)
    }

    /// Words the user can act on for an error from any layer. An error that only a change of settings can fix offers no retry.
    init(from error: any Error) {
        switch error {
        case let chatError as ChatError:
            self.init(from: chatError)
        case SpeechError.serverNotConfigured:
            self.init(message: Strings.errorSpeechNotConfigured, retryActionLabel: nil)
        case let imageError as ImageError:
            self.init(from: imageError)
        case let researchError as ResearchError:
            self.init(from: researchError)
        case is URLError:
            self.init(message: Strings.errorUnreachable)
        // swiftlint:disable:next no_default_case - the switch is over any error at all
        default:
            self.init(message: error.localizedDescription)
        }
    }

    private init(from error: ImageError) {
        switch error {
        case .serverNotConfigured:
            self.init(title: Strings.picture, message: Strings.errorPictureNotConfigured, retryActionLabel: nil)
        case .noModel:
            self.init(title: Strings.picture, message: Strings.errorPictureNoModel, retryActionLabel: nil)
        case .cannotEdit:
            self.init(title: Strings.picture, message: Strings.errorPictureCannotChange, retryActionLabel: nil)
        case .cannotEnlarge:
            self.init(title: Strings.picture, message: Strings.errorPictureCannotEnlarge, retryActionLabel: nil)
        case .failed(let message):
            self.init(title: Strings.picture, message: message.isEmpty ? Strings.errorPictureFailed : message)
        case .timedOut:
            self.init(title: Strings.picture, message: Strings.errorPictureTimedOut)
        }
    }

    private init(from error: ResearchError) {
        switch error {
        case .searchNotConfigured:
            self.init(title: Strings.research, message: Strings.errorResearchNotConfigured, retryActionLabel: nil)
        case .searchFailed:
            self.init(title: Strings.research, message: Strings.errorResearchSearchFailed)
        case .nothingFound:
            self.init(title: Strings.research, message: Strings.errorResearchNothingFound)
        case .nothingReadable:
            self.init(title: Strings.research, message: Strings.errorResearchNothingReadable)
        case .nothingRelevant:
            self.init(title: Strings.research, message: Strings.errorResearchNothingRelevant)
        }
    }

    private init(from error: ChatError) {
        switch error {
        case .serverNotConfigured:
            self.init(message: Strings.errorServerNotConfigured, retryActionLabel: nil)
        case .noModelSelected:
            self.init(message: Strings.errorNoModel, retryActionLabel: nil)
        case .unreachable:
            self.init(message: Strings.errorUnreachable)
        case .consentNeeded:
            self.init(message: Strings.errorConsentNeeded, retryActionLabel: nil)
        case .server(let message):
            self.init(message: message)
        case .cloud(let failure):
            self.init(message: failure.words, retryActionLabel: failure.isWorthRetrying ? Strings.retry : nil)
        }
    }
}

extension CloudFailureKind {
    /// Why the cloud provider could not be used, in words the user can act on.
    var words: String {
        switch self {
        case .notSetUp:
            Strings.cloudFailureNotSetUp
        case .keyRejected:
            Strings.cloudFailureKeyRejected
        case .limitReached:
            Strings.cloudFailureLimitReached
        case .outOfCredit:
            Strings.cloudFailureOutOfCredit
        case .modelNotFound:
            Strings.cloudFailureModelNotFound
        case .providerTrouble:
            Strings.cloudFailureProviderTrouble
        case .addressRefused:
            Strings.cloudFailureAddressRefused
        case .unreachable:
            Strings.cloudFailureUnreachable
        case .keyUnreadable:
            Strings.cloudFailureKeyUnreadable
        }
    }

    /// Whether trying again might work without anything being changed first.
    var isWorthRetrying: Bool {
        switch self {
        case .limitReached, .outOfCredit, .providerTrouble, .unreachable, .keyUnreadable:
            true
        case .notSetUp, .keyRejected, .modelNotFound, .addressRefused:
            false
        }
    }
}
