import HearthDomain
import SwiftUI

/// The bar above the chat: the chat list at one end; at the other, the private switch until the chat begins, and
/// from then on a new chat and the chat's own menu, with, before either, a ring that shows how much of the cloud plan
/// is used while a cloud model is chosen and a key for asking about the plan is saved. Beneath it, for a chat in a project, the project's name, for
/// a chat given a persona, the persona's name, and for a chat a scheduled task filed, a line saying so.
///
/// The model is chosen from the composer, where the message it will answer is written.
struct ChatHeader: View {
    let presenter: ChatPresenter

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        // A narrow screen opens the chats as a drawer; a wide one shows them beside the chat or puts them away.
        let isWide = horizontalSizeClass == .regular
        VStack(spacing: 0) {
            // A Mac's window has one flat row, with the chat's name in it; a phone or a tablet has floating buttons.
            if MacWindow.isUsed {
                macBar
            } else {
                bar(isWide: isWide)
                projectMark
                personaMark
                taskMark
            }
        }
        // The plan is asked about when the ring appears, and again after each reply. The store sees that it is not
        // asked too often.
        .task(id: presenter.showsCloudUsage) { await presenter.refreshUsageAction() }
        .onChange(of: presenter.viewModel.isStreaming) { _, isStreaming in
            guard !isStreaming else {
                return
            }
            Task { await presenter.refreshUsageAction() }
        }
    }

    private func bar(isWide: Bool) -> some View {
        HStack(spacing: HearthSpacing.s8) {
            GlassCircleButton(
                systemImage: isWide ? "sidebar.left" : "line.3.horizontal",
                label: isWide ? Strings.sidebarToggle : Strings.menuLabel,
                action: {
                    // Opening or closing the chats by this button is felt; a drag has the finger's own feedback.
                    Haptics.play(.light)
                    presenter.sidebarAction()
                }
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            privateMark
            // Before a chat has begun there is nothing to pin, share or start afresh, so the private switch stands
            // here alone. Once it has begun, a new chat and the chat's menu take its place. The usage ring stands
            // directly before whichever of the two is showing, so the two keep to the trailing edge.
            ZStack(alignment: .trailing) {
                HStack(spacing: 0) {
                    usageRing
                    privateToggle
                }
                .opacity(hasBegun ? 0 : 1)
                .allowsHitTesting(!hasBegun)
                .accessibilityHidden(hasBegun)
                HStack(spacing: 0) {
                    usageRing
                    chatControls
                }
                .opacity(hasBegun ? 1 : 0)
                .allowsHitTesting(hasBegun)
                .accessibilityHidden(!hasBegun)
            }
            .animation(.snappy, value: hasBegun)
        }
        .padding(.horizontal, HearthSpacing.s16)
        .padding(.vertical, HearthSpacing.s4)
    }

    /// Whether the open chat has a message in it yet.
    var hasBegun: Bool {
        !presenter.viewModel.conversation.messages.isEmpty
    }

    /// How much of the cloud plan is used, and the way to the usage sheet. It takes no room while no cloud model is
    /// chosen or no key for asking is saved, nor on a Mac.
    private var usageRing: some View {
        // A Mac shows the ring beneath its composer, beside the model it speaks of.
        let isShown = presenter.showsCloudUsage && !MacWindow.isUsed
        return UsageRingButton(percent: presenter.cloudUsageStore.usage?.mostUsedPercent) {
            Task { await presenter.usageAction() }
        }
        .frame(width: isShown ? nil : 0)
        .padding(.trailing, isShown ? HearthSpacing.s8 : 0)
        .opacity(isShown ? 1 : 0)
        .allowsHitTesting(isShown)
        .accessibilityHidden(!isShown)
        .animation(.snappy, value: isShown)
    }

    /// Makes a chat that has not yet begun private, or ordinary again.
    private var privateToggle: some View {
        let isPrivate = presenter.viewModel.conversation.isPrivate
        let canChange = presenter.isServerConfigured
        return GlassCircleButton(
            systemImage: isPrivate ? "eye.slash.fill" : "eye.slash",
            label: Strings.privateChat,
            isSelected: isPrivate,
            action: presenter.togglePrivateAction
        )
        .opacity(canChange ? 1 : 0)
        .allowsHitTesting(canChange)
        .accessibilityHidden(!canChange)
        .animation(.snappy, value: isPrivate)
    }

    /// Shows that a chat that has begun is private. It keeps its place when hidden, so the controls beside it do
    /// not move.
    private var privateMark: some View {
        let isShown = hasBegun && presenter.viewModel.conversation.isPrivate
        return Image(systemName: "eye.slash.fill")
            .font(.hearth(.footnote))
            .iconGlyphSize()
            .foregroundStyle(HearthColor.pine)
            .frame(width: HearthSize.glassButton, height: HearthSize.glassButton)
            .background(HearthColor.pineSoft, in: Circle())
            .opacity(isShown ? 1 : 0)
            .accessibilityLabel(Strings.privateChat)
            .accessibilityHidden(!isShown)
            .animation(.snappy, value: isShown)
    }

    /// The name of the project the chat belongs to, so that it is plain where the next message goes. It takes no
    /// room when the chat is in none.
    private var projectMark: some View {
        let name = presenter.chatProject?.name
        return HStack(spacing: HearthSpacing.s4) {
            Image(systemName: "folder")
                .font(.hearth(.caption2))
            Text(name ?? "")
                .font(.hearth(.caption))
                .lineLimit(1)
        }
        .foregroundStyle(HearthColor.mute)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, HearthSpacing.s16)
        .padding(.bottom, name == nil ? 0 : HearthSpacing.s4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Strings.chatInProject(name ?? ""))
        .folded(name == nil)
        .animation(.snappy, value: name)
    }

    /// Says that the hub filed this chat as the answer to a scheduled task. It takes no room for any other chat.
    private var taskMark: some View {
        let isShown = presenter.viewModel.conversation.taskID != nil
        return Label(isShown ? Strings.scheduledTaskMark : "", systemImage: "clock")
            .font(.hearth(.caption))
            .foregroundStyle(HearthColor.mute)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, HearthSpacing.s16)
            .padding(.bottom, isShown ? HearthSpacing.s4 : 0)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Strings.scheduledTaskMark)
            .folded(!isShown)
    }

    /// A new chat, and the menu of what can be done with this one, side by side in one pill.
    private var chatControls: some View {
        HStack(spacing: 0) {
            IconButton(systemImage: "square.and.pencil", label: Strings.newChat) {
                Task { await presenter.newChatAction() }
            }
            // The label carries its own name, so the menu is one element to VoiceOver, sized to its symbol.
            Menu {
                chatMenu
            } label: {
                Label(Strings.chatOptions, systemImage: "ellipsis")
                    .labelStyle(.iconOnly)
                    .font(HearthFont.icon)
                    .iconGlyphSize()
                    .foregroundStyle(HearthColor.ink)
                    .frame(width: HearthSize.iconButton, height: HearthSize.iconButton)
                    .minimumHitTarget()
                    .hoverHighlight(Circle())
            }
            .fixedSize()
            .accessibilityLabel(Strings.chatOptions)
            .largeContentLabel(Strings.chatOptions, systemImage: "ellipsis")
            // A file of the chat, asked for from this menu, is shared from here.
            .background(shareAnchor)
        }
        .padding(.horizontal, HearthSpacing.s4)
        .frame(height: HearthSize.glassButton)
        .glassSurface(Capsule())
    }

    /// What can be done with a chat that has begun, in the same order and words as the chat list's menu: pin it;
    /// rename it, file it in a project or take it out of one, tag it, share it; delete it. Between sharing and deleting, the
    /// chat's own menu also offers to learn from it, and after the pin it lists the chat's bookmarked messages.
    @ViewBuilder var chatMenu: some View {
        Section {
            Button(action: {
                Haptics.play(.light)
                Task { await presenter.togglePinAction() }
            }, label: {
                Label(presenter.isChatPinned ? Strings.unpin : Strings.pin, systemImage: presenter.isChatPinned ? "pin.slash" : "pin")
            })
            // Offered only once a message of the chat is bookmarked, so there is always something to list.
            if !presenter.bookmarks.isEmpty {
                Button(action: presenter.bookmarksAction) {
                    Label(Strings.bookmarks, systemImage: "bookmark")
                }
            }
        }
        Section {
            Button(action: presenter.renameChatAction) {
                Label(Strings.renameEllipsis, systemImage: "pencil")
            }
            let isInProject = presenter.chatProject != nil
            Button(action: presenter.projectAction) {
                Label(isInProject ? Strings.moveToProjectEllipsis : Strings.addToProjectEllipsis, systemImage: isInProject ? "folder" : "folder.badge.plus")
            }
            if isInProject {
                Button(action: { Task { await presenter.removeFromProjectAction() } }, label: {
                    Label(Strings.removeFromProject, systemImage: "folder.badge.minus")
                })
            }
            // A private chat carries no tags, so it is not offered any.
            if presenter.canTagChat {
                Button(action: presenter.chatTagsAction) {
                    Label(Strings.tagsEllipsis, systemImage: "tag")
                }
            }
            // Share leads to the ways of sharing: the chat's text, a PDF of it, or a web page.
            Menu {
                shareChoices
            } label: {
                Label(Strings.share, systemImage: "square.and.arrow.up")
            }
            .accessibilityLabel(Strings.share)
        }
        // Learning is offered where a reply may remember: not in a private chat, nor with memory switched off, nor
        // in a chat that holds a file, a photo or anything from the web.
        if presenter.canLearnFromChat {
            Section {
                Button(action: { Task { await presenter.learnFromChatAction() } }, label: {
                    Label(Strings.learnFromChat, systemImage: "lightbulb")
                })
                .disabled(presenter.viewModel.isStreaming || presenter.isLearningFromChat)
                .accessibilityLabel(Strings.learnFromChat)
            }
        }
        Section {
            // Deleting is asked about first, since it cannot be undone and reaches every synced device.
            Button(role: .destructive, action: presenter.requestDeleteChatAction) {
                Label(Strings.delete, systemImage: "trash")
            }
        }
    }
}
