import Foundation
import HearthDomain

/// When a limit is made whole, for the sheet to put into words: "Resets at 13:30", "Resets Tue 08:00", "Resets 1 Dec".
enum UsageResetKind: Hashable {
    /// Within a day: told by its time alone.
    case at(time: String)
    /// Further off: told by its weekday and time within a week, and by its day and month beyond that.
    case on(day: String)
}

/// The line under the sheet's heading, for the sheet to put into words.
enum UsageStatusKind: Hashable {
    case checking
    case failed(CloudUsageError)
    /// The service last answered at this time of day.
    case updated(time: String)
    case notChecked
}

/// How the usage sheet writes what the cloud service told it: moments, shares, money and counts. Pure, so that it can
/// be tested without a screen. The app's own follows the device's settings; `fixed` needs nothing of the device.
struct UsageWording {
    private static let day: TimeInterval = 24 * 3600
    private static let week: TimeInterval = 7 * day
    private static let fullPercent = 100.0
    private static let thousand = 1000.0

    /// A moment's time of day: `13:30`, `1:30 PM`.
    let time: (Date) -> String
    /// A moment's weekday and time: `Tue 08:00`.
    let weekdayTime: (Date) -> String
    /// A moment's day and month, without the year: `1 Dec`.
    let day: (Date) -> String
    let locale: Locale

    /// When a limit is made whole: the time alone when that is within a day, the weekday and time within a week, and
    /// the date beyond that. `nil` when the service gave no time, or one already past.
    func reset(_ resetsAt: Date?, now: Date) -> UsageResetKind? {
        guard let resetsAt, resetsAt > now else {
            return nil
        }
        let interval = resetsAt.timeIntervalSince(now)
        if interval < Self.day {
            return .at(time: time(resetsAt))
        }
        if interval < Self.week {
            return .on(day: weekdayTime(resetsAt))
        }
        return .on(day: day(resetsAt))
    }

    /// A share from 0 to 100 as a percentage, as the user's region writes one: `70%`.
    func percent(_ percent: Int) -> String {
        (Double(percent) / Self.fullPercent).formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// An amount in dollars, as the user's region writes one.
    func money(_ dollars: Double) -> String {
        dollars.formatted(.currency(code: "USD").locale(locale))
    }

    /// A count, shortened once it is in the thousands: `412`, `1.9M`.
    func count(_ number: Int) -> String {
        var value = Double(number)
        var suffix = ""
        for next in ["K", "M", "B", "T"] where value >= Self.thousand {
            value /= Self.thousand
            suffix = next
        }
        return value.formatted(.number.precision(.fractionLength(0...1)).locale(locale)) + suffix
    }

    /// The line under the heading: that the service is being asked, why it could not be, or when it last answered.
    func status(isLoading: Bool, failure: CloudUsageError?, checkedAt: Date?) -> UsageStatusKind {
        if isLoading {
            return .checking
        }
        if let failure {
            return .failed(failure)
        }
        if let checkedAt {
            return .updated(time: time(checkedAt))
        }
        return .notChecked
    }
}

extension UsageWording {
    /// Following the device: its 12- or 24-hour clock, and its language's own pattern for a time, a weekday and a
    /// day of the month.
    static var device: UsageWording {
        UsageWording(
            time: { $0.formatted(.dateTime.hour().minute()) },
            weekdayTime: { $0.formatted(.dateTime.weekday(.abbreviated).hour().minute()) },
            day: { $0.formatted(.dateTime.day().month(.abbreviated)) },
            locale: .autoupdatingCurrent
        )
    }

    /// Fixed patterns, for where the device cannot be asked: `13:30` on a 24-hour clock, `1:30 PM` on a 12-hour one,
    /// `Tue 08:00` and `1 Dec`, in the locale's words and the time zone's time.
    static func fixed(locale: Locale, timeZone: TimeZone, uses24Hour: Bool) -> UsageWording {
        let clock = uses24Hour ? "HH:mm" : "h:mm a"
        return UsageWording(
            time: pattern(clock, locale: locale, timeZone: timeZone),
            weekdayTime: pattern("EEE \(clock)", locale: locale, timeZone: timeZone),
            day: pattern("d MMM", locale: locale, timeZone: timeZone),
            locale: locale
        )
    }

    private static func pattern(_ text: String, locale: Locale, timeZone: TimeZone) -> (Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateFormat = text
        return { formatter.string(from: $0) }
    }
}

extension CloudUsageError {
    /// The failure in words the user can act on.
    var words: String {
        switch self {
        case .noKey:
            Strings.usageFailedNoKey
        case .keyRefused:
            Strings.usageFailedKeyRefused
        case .askedTooOften:
            Strings.usageFailedTooOften
        case .unavailable:
            Strings.usageFailedUnavailable
        }
    }
}

extension UsageResetKind {
    /// When the limit is made whole, in words.
    var words: String {
        switch self {
        case .at(let time):
            Strings.usageResetsAt(time: time)
        case .on(let day):
            Strings.usageResetsOn(day: day)
        }
    }
}

extension UsageStatusKind {
    var words: String {
        switch self {
        case .checking:
            Strings.checking
        case .failed(let failure):
            failure.words
        case .updated(let time):
            Strings.usageUpdated(time: time)
        case .notChecked:
            Strings.usageNotChecked
        }
    }
}
