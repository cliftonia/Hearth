import Foundation
import HearthDomain

/// Sorts conversations into the sidebar's dated groups, and lists the projects above them.
struct ConversationGrouper {
    /// How many of a chat's tags are read out with it.
    static let spokenTagLimit = 2

    /// The conversations grouped by when they were last changed. Pinned ones come first, whatever their age; then
    /// the chats scheduled tasks filed, newest first, which are listed there alone rather than among the dates.
    /// Empty groups are left out. A search does not go through here: what it finds is ranked, not grouped
    /// (`SidebarPresenter+Search`).
    ///
    /// - Parameters:
    ///   - projectID: The project whose chats alone are wanted; `nil` for every chat, in a project or not.
    ///   - projects: The projects that exist. A chat is marked as being in a project only if its project is among
    ///     them, so one left pointing at a project that has gone reads as an ordinary chat.
    func groups(
        from conversations: [Conversation],
        in projectID: Project.ID? = nil,
        projects: [Project] = [],
        now: Date,
        calendar: Calendar = .current
    ) -> [SidebarGroupViewConfiguration] {
        let known = Set(projects.map(\.id))
        let matching = conversations.filter { projectID == nil || $0.projectID == projectID }
        let grouped = Dictionary(grouping: matching) { conversation in
            group(for: conversation, now: now, calendar: calendar)
        }
        return SidebarGroupKind.allCases.compactMap { kind in
            guard var members = grouped[kind], !members.isEmpty else {
                return nil
            }
            if kind == .scheduledTasks {
                members.sort { $0.updatedAt > $1.updatedAt }
            }
            return SidebarGroupViewConfiguration(id: kind, title: title(for: kind), rows: members.map { row(for: $0, known: known) })
        }
    }

    /// One chat as a row of the list, in a dated group or among what a search found.
    ///
    /// - Parameter known: The projects that exist; a chat in any other reads as an ordinary chat.
    func row(for conversation: Conversation, known: Set<Project.ID>) -> SidebarRowViewConfiguration {
        SidebarRowViewConfiguration(
            id: conversation.id,
            title: conversation.title.isEmpty ? Strings.newChat : conversation.title,
            isPinned: conversation.isPinned,
            isPrivate: conversation.isPrivate,
            isInProject: conversation.projectID.map(known.contains) ?? false,
            isFromTask: conversation.taskID != nil,
            tags: Array(conversation.tags.prefix(Self.spokenTagLimit))
        )
    }

    /// The projects to list above the chats, in the order given: all of them, or while searching those whose name
    /// contains the query.
    func projects(from projects: [Project], query: String) -> [ProjectRowViewConfiguration] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        return projects
            .filter { needle.isEmpty || $0.name.localizedCaseInsensitiveContains(needle) }
            .map { ProjectRowViewConfiguration(id: $0.id, name: $0.name) }
    }

    /// Where a chat is listed: with the pinned ones if pinned, with the scheduled tasks' answers if a task filed it,
    /// and otherwise by its age.
    private func group(for conversation: Conversation, now: Date, calendar: Calendar) -> SidebarGroupKind {
        if conversation.isPinned {
            return .pinned
        }
        if conversation.taskID != nil {
            return .scheduledTasks
        }
        return kind(for: conversation.updatedAt, now: now, calendar: calendar)
    }

    /// Counts whole calendar days, so a chat from late last night is yesterday's however few hours ago it was.
    private func kind(for date: Date, now: Date, calendar: Calendar) -> SidebarGroupKind {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0:
            return .today
        case 1:
            return .yesterday
        case 2...7:
            return .previousWeek
        // swiftlint:disable:next no_default_case - the switch is over a number of days
        default:
            return .earlier
        }
    }

    private func title(for kind: SidebarGroupKind) -> String {
        switch kind {
        case .pinned:
            Strings.pinned
        case .scheduledTasks:
            Strings.tasks
        case .today:
            Strings.today
        case .yesterday:
            Strings.yesterday
        case .previousWeek:
            Strings.previousWeek
        case .earlier:
            Strings.earlier
        }
    }
}
