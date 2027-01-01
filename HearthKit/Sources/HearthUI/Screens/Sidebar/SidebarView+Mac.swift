import HearthDomain
import SwiftUI

// A Mac's chat list: rows that begin a chat, search, show the projects and open the scheduled tasks in place of the
// brand, and at the foot the user's own row, which opens the settings, in place of the floating buttons.
extension SidebarView {
    /// The diameter of the round badge that holds the user's initial.
    private static let badgeDiameter: CGFloat = 28
    /// How far the initial may shrink to stay inside its badge.
    private static let leastInitialScale: CGFloat = 0.6
    private static let fullPercent: CGFloat = 100
    /// Where the usage ring starts: at the top, as a clock's hand does.
    private static let ringStartAngle = Angle.degrees(-90)

    // MARK: Navigation

    /// The rows that stay above the list however far it is scrolled: a new chat, drawn as the chosen row is so that
    /// it reads as the first thing to do, and search, with the search field beneath it. While a project's chats are
    /// being looked at, the new chat is begun in that project, which the row names.
    func macNavigation(query: Binding<String>) -> some View {
        let newChatTitle = presenter.selectedProject.map { Strings.newChatIn(project: $0.name) } ?? Strings.newChat
        let isSearchShowing = presenter.viewModel.isSearchShowing
        return VStack(alignment: .leading, spacing: HearthSpacing.s2) {
            navigationRow(newChatTitle, systemImage: "plus", isProminent: true, action: presenter.newChatAction)
            navigationRow(Strings.searchChats, systemImage: "magnifyingglass", action: toggleSearch)
                .accessibilityLabel(isSearchShowing ? Strings.closeSearch : Strings.searchChats)
            searchField(text: query)
                .padding(.top, isSearchShowing ? HearthSpacing.s4 : 0)
        }
        .padding(.top, HearthSpacing.s4)
        .padding(.bottom, HearthSpacing.s2)
    }

    /// The Projects row, which is the heading of the projects listed beneath it: it folds them away or opens them
    /// again, saying how many it hides, and while there are none at all it makes the first. It cannot fold while
    /// searching, when every section is open.
    func macProjectsRow(count: Int) -> some View {
        let isFolded = isFolded(.projects)
        let isSearching = presenter.viewModel.hasSearchResults
        let hasProjects = presenter.hasProjects
        // With no project to show, the row makes the first one rather than doing nothing.
        let action = { hasProjects ? toggleFold(.projects) : presenter.newProjectAction() }
        let state = isFolded ? Strings.collapsedHiding(count) : Strings.expanded
        return navigationRow(Strings.projects, systemImage: "folder", action: action, trailing: {
            Text(count, format: .number)
                .font(.hearth(.footnote))
                .foregroundStyle(HearthColor.mute)
                .opacity(isFolded && hasProjects ? 1 : 0)
            Image(systemName: "chevron.down")
                .font(.hearth(.caption2).weight(.semibold))
                .foregroundStyle(HearthColor.mute)
                .rotationEffect(.degrees(isFolded ? -90 : 0))
                .opacity(hasProjects && !isSearching ? 1 : 0)
        })
        .disabled(isSearching && hasProjects)
        .accessibilityValue(hasProjects ? state : Strings.noProjects)
        .accessibilityAddTraits(.isHeader)
    }

    /// Opens the page of scheduled tasks. It stands beneath the projects, above the chats. Left out on an iPhone or
    /// iPad, where the page is reached through the settings.
    @ViewBuilder var macTasksRow: some View {
        if MacWindow.isUsed {
            navigationRow(Strings.tasks, systemImage: "clock", action: presenter.tasksAction)
        }
    }

    /// A row the height of a chat's that leads somewhere: a symbol, then its words.
    private func navigationRow(_ title: String, systemImage: String, isProminent: Bool = false, action: @escaping () -> Void) -> some View {
        navigationRow(title, systemImage: systemImage, isProminent: isProminent, action: action, trailing: { EmptyView() })
    }

    /// A row the height of a chat's that leads somewhere: a symbol, its words, and whatever marks follow them, which
    /// VoiceOver passes over. A prominent row is filled as the chosen chat is.
    private func navigationRow<Trailing: View>(
        _ title: String,
        systemImage: String,
        isProminent: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: HearthRadius.row, style: .continuous)
        return Button(action: action) {
            HStack(spacing: HearthSpacing.s8) {
                Image(systemName: systemImage)
                    .font(.hearth(.footnote).weight(isProminent ? .semibold : .regular))
                    .foregroundStyle(HearthColor.ink)
                    .frame(width: rowSymbolWidth)
                    .accessibilityHidden(true)
                Text(title)
                    .font(HearthFont.listRow.weight(isProminent ? .medium : .regular))
                    .foregroundStyle(HearthColor.ink)
                    .lineLimit(titleLineLimit)
                    .frame(maxWidth: .infinity, alignment: .leading)
                trailing()
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, HearthSpacing.s10)
            .padding(.vertical, Self.rowVerticalPadding)
            .background(isProminent ? HearthColor.bubble : .clear, in: shape)
            .contentShape(Rectangle())
            .hoverHighlight(shape)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, HearthSpacing.s8)
    }

    // MARK: The foot

    /// The user's own row beneath the list, under a hairline: their initial in a round badge, their name, and the
    /// dot that says whether the server can be reached. It opens the settings, and is read as the settings button
    /// is. Left out on an iPhone or iPad, where Settings and New chat float over the end of the list.
    @ViewBuilder var macFoot: some View {
        if MacWindow.isUsed {
            let status = presenter.status
            let account = presenter.account
            let shape = RoundedRectangle(cornerRadius: HearthRadius.row, style: .continuous)
            VStack(spacing: 0) {
                Hairline()
                HStack(spacing: 0) {
                    Button(action: presenter.settingsAction) {
                        HStack(spacing: HearthSpacing.s10) {
                            accountBadge(initial: account.initial)
                            Text(account.name ?? Strings.settings)
                                .font(HearthFont.listRow)
                                .foregroundStyle(HearthColor.ink)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            statusDot(isOnline: status.isOnline)
                        }
                        .padding(.horizontal, HearthSpacing.s10)
                        .padding(.vertical, HearthSpacing.s8)
                        .contentShape(Rectangle())
                        .hoverHighlight(shape)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Strings.settings)
                    .accessibilityValue(Strings.serverStatusValue(host: status.host, detail: status.detail))
                    usageRing
                }
                .padding(.horizontal, HearthSpacing.s8)
                .padding(.top, HearthSpacing.s8)
                .padding(.bottom, HearthSpacing.s10)
            }
        }
    }

    /// How much of the cloud plan is used, as a small ring at the row's end that opens the usage sheet. It takes no
    /// room while the open chat shows no usage.
    private var usageRing: some View {
        let percent = presenter.cloudUsagePercent()
        let isNearlySpent = (percent ?? 0) >= CloudUsage.nearlySpentPercent
        let value = percent.map { Strings.usageRingValue(number: $0) } ?? ""
        let isShown = presenter.showsCloudUsage()
        return Button(action: presenter.usageAction) {
            ZStack {
                Circle()
                    .stroke(HearthColor.line, lineWidth: HearthSize.usageRingSmallLine)
                Circle()
                    .trim(from: 0, to: CGFloat(percent ?? 0) / Self.fullPercent)
                    .stroke(
                        isNearlySpent ? HearthColor.danger : HearthColor.pine,
                        style: StrokeStyle(lineWidth: HearthSize.usageRingSmallLine, lineCap: .round)
                    )
                    .rotationEffect(Self.ringStartAngle)
            }
            .frame(width: HearthSize.usageRingSmall, height: HearthSize.usageRingSmall)
            .padding(HearthSpacing.s10)
            .contentShape(Rectangle())
            .hoverHighlight(Circle())
        }
        .buttonStyle(.plain)
        .animation(.snappy, value: percent)
        .help(value.isEmpty ? Strings.usageRingLabel : value)
        .accessibilityLabel(Strings.usageRingLabel)
        .accessibilityValue(value)
        // Folding takes its height away; its width goes too, so the row's dot stands at the row's end.
        .frame(width: isShown ? nil : 0)
        .folded(!isShown)
    }

    /// The user's initial on a soft round fill, or the settings' own symbol while no name has been given. Both stay
    /// in place, so the badge is not built again as a name is typed.
    private func accountBadge(initial: String) -> some View {
        ZStack {
            Circle()
                .fill(initial.isEmpty ? HearthColor.bubble : HearthColor.pineSoft)
            Image(systemName: "gearshape")
                .font(.hearth(.footnote))
                .iconGlyphSize()
                .foregroundStyle(HearthColor.ink)
                .opacity(initial.isEmpty ? 1 : 0)
            Text(initial)
                .font(.hearth(.footnote).weight(.semibold))
                .iconGlyphSize()
                .foregroundStyle(HearthColor.pine)
                .lineLimit(1)
                .minimumScaleFactor(Self.leastInitialScale)
                .opacity(initial.isEmpty ? 0 : 1)
        }
        .frame(width: Self.badgeDiameter, height: Self.badgeDiameter)
        .accessibilityHidden(true)
    }
}
