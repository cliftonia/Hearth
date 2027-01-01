import Foundation
import HearthCore
import HearthData

extension CloudUsage {
    /// What the service's two answers say, in the app's own terms. Either may be missing, and so may any part.
    init(balance: CloudBalanceDTO?, week: CloudUsageDTO?) {
        let included = balance?.included
        var allowance: Allowance?
        if let total = included?.allowanceUsd, let remaining = included?.balanceUsd {
            allowance = Allowance(remainingUsd: remaining, totalUsd: total, resetsAt: Self.moment(included?.period?.until))
        }
        self.init(
            session: Limit(from: included?.session),
            weekly: Limit(from: included?.weekly),
            allowance: allowance,
            purchasedUsd: balance?.purchased?.balanceUsd,
            week: Week(from: week?.totals)
        )
    }

    /// A moment as the service writes it, with or without fractions of a second. `nil` for anything else: a moment
    /// written oddly is left out, not guessed.
    static func moment(_ text: String?) -> Date? {
        guard let text else {
            return nil
        }
        return (try? Date(text, strategy: .iso8601)) ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }
}

extension CloudUsage.Limit {
    /// The service says how much is left; the app shows how much is used.
    init?(from dto: CloudLimitDTO?) {
        guard let remaining = dto?.remainingPercent, remaining.isFinite else {
            return nil
        }
        // Clamped before it is made a whole number, so that no figure, however large, overflows one.
        let used = (Double(CloudUsage.fullPercent) - remaining).clamped(to: 0...Double(CloudUsage.fullPercent))
        self.init(usedPercent: Int(used.rounded()), resetsAt: CloudUsage.moment(dto?.resetsAt))
    }
}

extension CloudUsage.Week {
    init?(from dto: CloudUsageTotalsDTO?) {
        guard let dto else {
            return nil
        }
        // Added without trapping, whatever the service sent: a sum too large to hold is shown as the largest count.
        let (tokens, isTooLarge) = (dto.inputTokens ?? 0).addingReportingOverflow(dto.outputTokens ?? 0)
        self.init(requestCount: dto.requestCount ?? 0, tokenCount: isTooLarge ? .max : tokens, costUsd: dto.usageUsd)
    }
}

extension CloudUsageError {
    private static let statusUnauthorised = 401
    private static let statusForbidden = 403
    private static let statusTooMany = 429

    /// What a failed request means to the user.
    init(from error: any Error) {
        if let known = error as? CloudUsageError {
            self = known
            return
        }
        guard case HTTPError.status(let code, _) = error else {
            self = .unavailable
            return
        }
        switch code {
        case Self.statusUnauthorised, Self.statusForbidden:
            self = .keyRefused
        case Self.statusTooMany:
            self = .askedTooOften
        // swiftlint:disable:next no_default_case - the switch is over an HTTP status, a number
        default:
            self = .unavailable
        }
    }
}
