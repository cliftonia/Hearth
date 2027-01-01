import Foundation

/// What the launch arguments ask of the welcome tour.
public enum TourLaunchKind: Hashable, Sendable {
    /// Nothing was asked: the tour shows on a new install and nowhere else.
    case automatic
    /// The tour shows at this launch whatever is saved, as a test of it asks.
    case forced
    /// The tour stays away and nothing about it is saved, as while pictures of the app are taken.
    case suppressed
}

/// What is done about the welcome tour once the saved chats have been read.
public enum TourDecisionKind: Hashable, Sendable {
    /// The tour is shown.
    case show
    /// The tour is not shown and is noted as seen: the app was in use before there was a tour.
    case markSeen
    /// Nothing is shown and nothing is noted.
    case leave
}

/// Decides whether the welcome tour shows as the app opens.
///
/// A new install is one with no note that the tour was seen and no saved chats. Someone who has chats already is
/// updating the app, and is not interrupted: the tour is noted as seen for them.
public struct TourRules: Sendable {
    public init() {}

    /// What the launch arguments ask.
    ///
    /// - Parameters:
    ///   - showTourArgument: The value of `-HearthShowTour`, or `nil` when it was not given. `YES` shows the tour
    ///     at this launch, `NO` keeps it away.
    ///   - usesStandIns: Whether the app is showing the sample data its pictures are taken with.
    public func launch(showTourArgument: Bool?, usesStandIns: Bool) -> TourLaunchKind {
        if let showTourArgument {
            return showTourArgument ? .forced : .suppressed
        }
        return usesStandIns ? .suppressed : .automatic
    }

    /// What to do once the saved chats have been read.
    public func decision(launch: TourLaunchKind, hasSeenTour: Bool, hasConversations: Bool) -> TourDecisionKind {
        switch launch {
        case .forced:
            return .show
        case .suppressed:
            return .leave
        case .automatic:
            if hasSeenTour {
                return .leave
            }
            return hasConversations ? .markSeen : .show
        }
    }
}
