import Foundation

// The shapes the cloud service that hosts cloud models answers with when asked about an account's plan. Moments are
// kept as the text the service wrote; the domain reads them.

/// The answer to `GET /api/balance`: what is left of the plan's allowance and of any credit bought. Every part is
/// optional, as plans differ in what they have.
public struct CloudBalanceDTO: Decodable, Sendable, Equatable {
    public let included: CloudIncludedDTO?
    public let purchased: CloudPurchasedDTO?

    public init(included: CloudIncludedDTO? = nil, purchased: CloudPurchasedDTO? = nil) {
        self.included = included
        self.purchased = purchased
    }
}

/// What the plan itself includes: an allowance in money for the period, or a session and a weekly limit.
public struct CloudIncludedDTO: Decodable, Sendable, Equatable {
    public let balanceUsd: Double?
    public let allowanceUsd: Double?
    public let period: CloudPeriodDTO?
    public let session: CloudLimitDTO?
    public let weekly: CloudLimitDTO?

    public init(
        balanceUsd: Double? = nil,
        allowanceUsd: Double? = nil,
        period: CloudPeriodDTO? = nil,
        session: CloudLimitDTO? = nil,
        weekly: CloudLimitDTO? = nil
    ) {
        self.balanceUsd = balanceUsd
        self.allowanceUsd = allowanceUsd
        self.period = period
        self.session = session
        self.weekly = weekly
    }

    private enum CodingKeys: String, CodingKey {
        case balanceUsd = "balance_usd"
        case allowanceUsd = "allowance_usd"
        case period, session, weekly
    }
}

/// A limit that resets on a clock of its own: how much of it is left, and when it is next made whole.
public struct CloudLimitDTO: Decodable, Sendable, Equatable {
    public let remainingPercent: Double?
    public let resetsAt: String?

    public init(remainingPercent: Double? = nil, resetsAt: String? = nil) {
        self.remainingPercent = remainingPercent
        self.resetsAt = resetsAt
    }

    private enum CodingKeys: String, CodingKey {
        case remainingPercent = "remaining_percent"
        case resetsAt = "resets_at"
    }
}

/// The span of time an allowance is for.
public struct CloudPeriodDTO: Decodable, Sendable, Equatable {
    public let from: String?
    public let until: String?

    public init(from: String? = nil, until: String? = nil) {
        self.from = from
        self.until = until
    }
}

/// Credit bought on top of the plan.
public struct CloudPurchasedDTO: Decodable, Sendable, Equatable {
    public let balanceUsd: Double?

    public init(balanceUsd: Double? = nil) {
        self.balanceUsd = balanceUsd
    }

    private enum CodingKeys: String, CodingKey {
        case balanceUsd = "balance_usd"
    }
}

/// The answer to `GET /api/usage`: what was asked of the cloud service over a span of time. Only the totals are read.
public struct CloudUsageDTO: Decodable, Sendable, Equatable {
    public let totals: CloudUsageTotalsDTO?

    public init(totals: CloudUsageTotalsDTO? = nil) {
        self.totals = totals
    }
}

/// What a span of time came to, over every model.
public struct CloudUsageTotalsDTO: Decodable, Sendable, Equatable {
    public let requestCount: Int?
    public let usageUsd: Double?
    public let inputTokens: Int?
    public let outputTokens: Int?

    public init(requestCount: Int? = nil, usageUsd: Double? = nil, inputTokens: Int? = nil, outputTokens: Int? = nil) {
        self.requestCount = requestCount
        self.usageUsd = usageUsd
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
    }

    private enum CodingKeys: String, CodingKey {
        case requestCount = "request_count"
        case usageUsd = "usage_usd"
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
    }
}
