import Foundation
import HearthDomain

extension AppDependencies {
    /// What the launch arguments ask of the welcome tour, in a debug build: `-HearthShowTour YES` shows it at this
    /// launch whatever is saved, `-HearthShowTour NO` keeps it away, and so does `-HearthScreenshots YES`, whose
    /// pictures are of the app in use. A build that ships takes no notice of either.
    static var tourLaunch: TourLaunchKind {
        #if DEBUG
        let defaults = UserDefaults.standard
        let isAsked = defaults.object(forKey: "HearthShowTour") != nil
        return TourRules().launch(
            showTourArgument: isAsked ? defaults.bool(forKey: "HearthShowTour") : nil,
            usesStandIns: defaults.bool(forKey: "HearthScreenshots")
        )
        #else
        return .automatic
        #endif
    }
}
