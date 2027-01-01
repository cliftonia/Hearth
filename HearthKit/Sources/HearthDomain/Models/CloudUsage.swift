import Foundation
import HearthCore

/// How much of the cloud plan has been used, as the service that hosts cloud models last told it.
public struct CloudUsage: Sendable, Equatable {
    /// A limit that is made whole again at a set time.
    public struct Limit: Sendable, Equatable {
        /// How much of it is used, from 0 to 100.
        public let usedPercent: Int
        /// When it is made whole.
        public let resetsAt: Date?

        /// - Parameter usedPercent: How much of it is used. Whatever is given, what is kept is from 0 to 100.
        public init(usedPercent: Int, resetsAt: Date? = nil) {
            self.usedPercent = usedPercent.clamped(to: 0...CloudUsage.fullPercent)
            self.resetsAt = resetsAt
        }
    }

    /// An allowance in money that the plan includes for each period.
    public struct Allowance: Sendable, Equatable {
        public let remainingUsd: Double
        public let totalUsd: Double
        public let resetsAt: Date?

        public init(remainingUsd: Double, totalUsd: Double, resetsAt: Date? = nil) {
            self.remainingUsd = remainingUsd
            self.totalUsd = totalUsd
            self.resetsAt = resetsAt
        }

        /// How much of it is used, from 0 to 100.
        public var usedPercent: Int {
            guard totalUsd > 0 else {
                return 0
            }
            let used = (Double(CloudUsage.fullPercent) * (totalUsd - remainingUsd) / totalUsd).rounded()
            return Int(used.clamped(to: 0...Double(CloudUsage.fullPercent)))
        }
    }

    /// What was asked of the service over the last seven days.
    public struct Week: Sendable, Equatable {
        public let requestCount: Int
        public let tokenCount: Int
        public let costUsd: Double?

        public init(requestCount: Int, tokenCount: Int, costUsd: Double? = nil) {
            self.requestCount = requestCount
            self.tokenCount = tokenCount
            self.costUsd = costUsd
        }
    }

    /// From how full a limit is shown as nearly spent.
    public static let nearlySpentPercent = 90
    /// All of a limit.
    static let fullPercent = 100

    public let session: Limit?
    public let weekly: Limit?
    public let allowance: Allowance?
    /// Credit bought on top of the plan, in dollars.
    public let purchasedUsd: Double?
    public let week: Week?

    public init(session: Limit? = nil, weekly: Limit? = nil, allowance: Allowance? = nil, purchasedUsd: Double? = nil, week: Week? = nil) {
        self.session = session
        self.weekly = weekly
        self.allowance = allowance
        self.purchasedUsd = purchasedUsd
        self.week = week
    }

    /// The fullest of the plan's limits, from 0 to 100: the one that will stop the chat first. `nil` when the
    /// service told of no limit.
    public var mostUsedPercent: Int? {
        [session?.usedPercent, weekly?.usedPercent, allowance?.usedPercent].compactMap { $0 }.max()
    }
}

/// Why the cloud plan's usage could not be shown.
public enum CloudUsageError: Error, Sendable, Equatable {
    /// No key has been saved on this device.
    case noKey
    /// The service would not accept the key.
    case keyRefused
    /// The service was asked too often and wants a pause.
    case askedTooOften
    /// The service could not be reached, or did not answer as expected.
    case unavailable
}
