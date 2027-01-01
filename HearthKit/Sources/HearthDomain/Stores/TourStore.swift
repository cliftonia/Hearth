import Foundation

/// Whether the welcome tour has been seen on this device, kept between launches.
///
/// It is kept apart from the settings, so that erasing everything on the device, which resets them, does not bring
/// the tour back: a device that has been erased is not a new install.
@MainActor
public final class TourStore {
    public private(set) var hasSeenTour: Bool

    private let save: (Bool) -> Void

    /// - Parameters:
    ///   - load: Reads whether the tour was seen.
    ///   - save: Writes it.
    public init(load: () -> Bool, save: @escaping (Bool) -> Void) {
        hasSeenTour = load()
        self.save = save
    }

    /// Notes that the tour was seen, or that it is not owed, so that it does not show by itself again.
    public func markSeen() {
        guard !hasSeenTour else {
            return
        }
        hasSeenTour = true
        save(true)
    }
}

public extension TourStore {
    /// Kept in the user defaults.
    static func live(userDefaults: UserDefaults = .standard) -> TourStore {
        let key = "hasSeenTour"
        return TourStore(
            load: { userDefaults.bool(forKey: key) },
            save: { userDefaults.set($0, forKey: key) }
        )
    }
}
