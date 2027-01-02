import HearthDomain
import SwiftUI

/// The chat screen: the conversation or its empty state, with the header floating over its head and the composer,
/// under any error, floating over its foot, so that the conversation scrolls on beneath both.
struct ChatView: View {
    private static let followUpsID = "followUps"
    /// The very end of the conversation, beneath whatever it ends with.
    private static let endID = "end"
    private static let messageSpacing: CGFloat = 22
    /// Whether a new chat's composer rests in the middle of the window under the greeting, as on a Mac, whose window
    /// is too tall to leave it alone at the foot.
    #if targetEnvironment(macCatalyst)
    private static let centersNewChat = true
    #else
    private static let centersNewChat = false
    #endif

    let presenter: ChatPresenter

    @Environment(\.scenePhase) private var scenePhase
    /// How much of the conversation's foot the composer and the keyboard cover, as it last was.
    @State private var footInset: CGFloat = 0
    /// Whether the conversation rests at its latest message, and not where the reader scrolled back to.
    @State private var isAtFoot = true
    /// The message just scrolled to, from the list of bookmarks or from a search across the chats, marked for a
    /// moment so that it is found at a glance.
    @State private var highlightedMessageID: Message.ID?

    var body: some View {
        let viewModel = presenter.viewModel
        // With nothing said yet, a Mac's composer rises to the middle, the greeting resting on it.
        let isCentred = Self.centersNewChat && presenter.isNewChat
        VStack(spacing: 0) {
            // Both stay in the tree with one of them hidden, rather than being swapped, so neither is rebuilt as a chat begins.
            ZStack(alignment: isCentred ? .bottom : .center) {
                messageList(viewModel: viewModel)
                    .opacity(viewModel.conversation.messages.isEmpty ? 0 : 1)
                EmptyChatSection(
                    isServerConfigured: presenter.isServerConfigured,
                    greeting: presenter.greeting,
                    isPrivate: viewModel.conversation.isPrivate,
                    settingsAction: presenter.settingsAction,
                    cloudProvidersAction: presenter.cloudProvidersAction
                )
                    .opacity(viewModel.conversation.messages.isEmpty ? 1 : 0)
                    .allowsHitTesting(viewModel.conversation.messages.isEmpty)
                    .accessibilityHidden(!viewModel.conversation.messages.isEmpty)
            }
            // It may shrink to nothing, so a tall keyboard squeezes this and never pushes the composer beneath itself.
            .frame(minHeight: 0, maxHeight: .infinity)
            .frame(maxWidth: .infinity)
            // A tap anywhere in the conversation puts the keyboard away, without taking the tap from what was tapped.
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded { Keyboard.dismiss() })
            .modifier(ChatBarsPlacement(presenter: presenter, isCentred: isCentred))
        }
        .background(HearthColor.paper.ignoresSafeArea())
        .animation(.snappy, value: viewModel.error)
        .animation(.snappy, value: isCentred)
        // One haptic as a turn ends, never while its text streams: soft for a reply, fuller for a picture.
        // Nothing is played for a turn that ends off screen, or one that came to nothing.
        .onChange(of: viewModel.isStreaming) { _, isStreaming in
            let last = viewModel.conversation.messages.last
            guard !isStreaming, scenePhase == .active, viewModel.error == nil, let last, last.role == .assistant, !last.isEmpty else {
                return
            }
            Haptics.play(last.isPicture ? .success : .soft)
        }
        .haptic(.error, trigger: viewModel.error) { _, new in new != nil }
        .alert(Strings.renameChat, isPresented: Bindable(viewModel).isRenamingChat) {
            TextField(Strings.chatTitle, text: Bindable(viewModel).chatTitleDraft)
            Button(Strings.cancel, role: .cancel) {}
            Button(Strings.save) { Task { await presenter.commitRenameChatAction() } }
        }
        .confirmationDialog(Strings.deleteChatQuestion, isPresented: Bindable(viewModel).isConfirmingDeleteChat, titleVisibility: .visible) {
            Button(Strings.deleteChat, role: .destructive) {
                Haptics.play(.warning)
                Task { await presenter.deleteChatAction() }
            }
            Button(Strings.cancel, role: .cancel) {}
        } message: {
            Text(presenter.deleteChatDetail)
        }
        .alert(Strings.consentTitle(recipient: presenter.consentRecipientName), isPresented: Bindable(viewModel).isAskingConsent) {
            Button(Strings.consentAllow) { Task { await presenter.giveConsentAction() } }
            Button(Strings.consentRefuse, role: .cancel, action: presenter.refuseConsentAction)
        } message: {
            Text(Strings.consentMessage(recipient: presenter.consentRecipientName))
        }
        // On a Mac the model picker is a popover that hangs from the model chip, so no sheet is presented for it.
        .sheet(isPresented: MacWindow.isUsed ? .constant(false) : Bindable(viewModel).isModelPickerPresented) {
            ModelPickerSheet(presenter: presenter)
        }
        .sheet(isPresented: Bindable(viewModel).isUsagePresented) {
            UsageSheet(presenter: presenter)
        }
        .sheet(item: Bindable(viewModel).promptBlanks) { request in
            PromptBlanksSheet(presenter: presenter, request: request)
        }
        .sheet(item: Bindable(viewModel).comparedMessageID) { id in
            CompareSheet(presenter: presenter, messageID: id)
        }
        .sheet(isPresented: Bindable(viewModel).isBookmarksPresented) {
            BookmarksSheet(presenter: presenter)
        }
        .task { await presenter.loadAction() }
    }

    /// The messages, the latest notice and suggestions beneath them, kept scrolled to the newest.
    private func messageList(viewModel: ChatViewModel) -> some View {
        let messages = viewModel.conversation.messages
        // The height that shows between the bars is read as the conversation is laid out, and not kept from the pass
        // before: while a new chat's composer drops to the foot that height changes with every frame, and a
        // conversation a frame behind it is shorter than its room and is thrown to the foot and back.
        return GeometryReader { room in
            messageScroll(messages, viewModel: viewModel, visibleHeight: room.size.height)
        }
    }

    private func messageScroll(_ messages: [Message], viewModel: ChatViewModel, visibleHeight: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    messageStack(messages, viewModel: viewModel)
                    endMark
                }
                .padding(.horizontal, HearthSpacing.s16)
                .padding(.vertical, HearthSpacing.s12)
                .frame(maxWidth: HearthSize.readingWidth)
                // At least as tall as what can be seen, with the messages at its head: a short conversation then
                // starts at the top and grows downwards, while a long one still rests on its latest message.
                .frame(maxWidth: .infinity, minHeight: visibleHeight, alignment: .top)
            }
            .defaultScrollAnchor(.bottom)
            .softScrollFoot()
            .scrollDismissesKeyboard(.interactively)
            // A chat opens at its latest reply. The composer floats over the foot of the conversation and is measured
            // only once it is laid out, so the place is found again then, rather than left where the first pass put it.
            // A chat opened at one of its messages, as from a search, rests on that message instead.
            .onChange(of: viewModel.conversation.id, initial: true) {
                Task { @MainActor in
                    scrollToRest(proxy)
                }
            }
            // When the keyboard rises, or the composer grows a line, the end of the conversation rises with it
            // rather than being left beneath them.
            .onGeometryChange(for: CGFloat.self, of: \.safeAreaInsets.bottom) { inset in
                let hasGrown = inset > footInset
                footInset = inset
                if hasGrown {
                    withAnimation(.snappy) {
                        proxy.scrollTo(Self.endID, anchor: .bottom)
                    }
                }
            }
            // A reply is followed down the screen as it is written, for as long as the reader stays at its foot.
            .tracksScrollFoot($isAtFoot)
            .onChange(of: (messages.last?.text.count ?? 0) + (messages.last?.thinking.count ?? 0)) {
                if viewModel.isStreaming, isAtFoot {
                    proxy.scrollTo(Self.endID, anchor: .bottom)
                }
            }
            .onChange(of: messages.count) {
                // A message sent or begun brings the reader back to the foot, wherever a jump had taken them.
                isAtFoot = true
                if let id = messages.last?.id {
                    withAnimation(.snappy) {
                        proxy.scrollTo(id, anchor: .bottom)
                    }
                }
            }
            .onChange(of: viewModel.followUps) {
                withAnimation(.snappy) {
                    proxy.scrollTo(Self.followUpsID, anchor: .bottom)
                }
            }
            .modifier(MessageJump(presenter: presenter, proxy: proxy, isAtFoot: $isAtFoot, highlightedID: $highlightedMessageID))
        }
    }

    /// Puts a chat that has just taken the screen where it rests: at the message it was opened for, which is the
    /// one marked if it is one of the chat's, and otherwise at its end.
    private func scrollToRest(_ proxy: ScrollViewProxy) {
        if let id = highlightedMessageID, presenter.viewModel.conversation.messages.contains(where: { $0.id == id }) {
            proxy.scrollTo(id, anchor: .top)
        } else {
            proxy.scrollTo(Self.endID, anchor: .bottom)
        }
    }

    /// Nothing to see: a place to scroll to that is always the end.
    private var endMark: some View {
        Color.clear
            .frame(height: 0)
            .id(Self.endID)
            .accessibilityHidden(true)
    }

    /// The messages one under another, then the latest notice and the suggested questions.
    private func messageStack(_ messages: [Message], viewModel: ChatViewModel) -> some View {
        // The message a long chat is now sent from; what came before it reaches the model as a summary.
        let checkpointID = ChatCompactor.checkpointID(in: messages)
        return LazyVStack(alignment: .leading, spacing: Self.messageSpacing) {
            ForEach(messages) { message in
                VStack(spacing: 0) {
                    SummaryNoticeLine()
                        .padding(.bottom, Self.messageSpacing)
                        .folded(message.id != checkpointID)
                    messageSection(message, isLast: message.id == messages.last?.id, viewModel: viewModel)
                }
                .jumpHighlight(message.id == highlightedMessageID)
                .id(message.id)
            }
            if let notice = presenter.shownMemoryNotice {
                MemoryNoticeSection(notice: notice)
            }
            if !viewModel.followUps.isEmpty, !viewModel.isStreaming {
                FollowUpSection(questions: viewModel.followUps) { question in
                    Task { await presenter.followUpAction(question) }
                }
                .id(Self.followUpsID)
                .transition(.opacity)
            }
        }
        .animation(.snappy, value: viewModel.followUps)
        .animation(.snappy, value: presenter.shownMemoryNotice)
    }

    /// One message, with the passing state and the actions that apply to it.
    private func messageSection(_ message: Message, isLast: Bool, viewModel: ChatViewModel) -> some View {
        MessageSection(
            message: message,
            isStreaming: viewModel.isStreaming && isLast,
            isSpeaking: viewModel.speakingMessageID == message.id,
            searchingQuery: isLast ? viewModel.searchingQuery : nil,
            pictureStatus: isLast ? viewModel.pictureStatus : nil,
            researchStatus: isLast ? viewModel.researchStatus : nil,
            speakAction: presenter.isSpeechAvailable ? { Task { await presenter.speakAction(message.id) } } : nil,
            editAction: viewModel.isStreaming ? nil : { presenter.editAction(message.id) },
            retryAction: isLast ? { Task { await presenter.regenerateAction() } } : nil,
            copyAction: { presenter.copyAction(message.text) },
            versionAction: viewModel.isStreaming ? nil : { offset in Task { await presenter.stepReplyVersionAction(of: message.id, by: offset) } },
            canvasAction: { index in presenter.canvasAction(CanvasReference(messageID: message.id, index: index)) },
            savePictureAction: { await presenter.savePictureAction($0) },
            threadVersion: presenter.versionPlace(of: message.id),
            canSwitchThreadVersion: presenter.canSwitchVersion,
            threadVersionAction: { offset in Task { await presenter.switchVersionAction(at: message.id, by: offset) } },
            anotherModel: anotherModel(for: message),
            compareAction: presenter.canCompare(message) ? { presenter.compareAction(message.id) } : nil,
            versionModelName: ReplyComparison.shownModelName(of: message),
            bookmarkAction: { Task { await presenter.toggleBookmarkAction(message.id) } }
        )
    }

    /// The models another answer to the given reply can be asked of; `nil` where none can be asked.
    private func anotherModel(for message: Message) -> AnotherModelMenu.Configuration? {
        guard presenter.canAskAnotherModel(for: message) else {
            return nil
        }
        let chatModelID = presenter.viewModel.selectedModel?.id
        return AnotherModelMenu.Configuration(models: presenter.models, customProviderName: presenter.customProviderName, chatModelID: chatModelID) { model in
            Task { await presenter.askAnotherModelAction(model) }
        }
    }
}

/// What stands at the foot of the chat: any error, and under it the composer. Beneath a Mac's new chat card, the row
/// that chooses the chat's project and its model.
private struct ChatFooter: View {
    let presenter: ChatPresenter

    var body: some View {
        let viewModel = presenter.viewModel
        VStack(spacing: 0) {
            if let error = viewModel.error {
                ErrorBannerSection(
                    configuration: error,
                    retryAction: { Task { await presenter.retryAction() } },
                    dismissAction: { viewModel.error = nil }
                )
                .frame(maxWidth: HearthSize.readingWidth)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            ComposerFooter(presenter: presenter)
                .frame(maxWidth: HearthSize.readingWidth)
            if MacWindow.isUsed {
                ChatOptionsRow(presenter: presenter)
                    .frame(maxWidth: HearthSize.readingWidth)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Where the chat's bars go: the header floating over the head of the conversation and the composer over its foot,
/// with the conversation scrolling on beneath both.
private struct ChatBarsPlacement: ViewModifier {
    let presenter: ChatPresenter
    /// Whether the composer rests in the middle of the window, as a new chat's does on a Mac.
    let isCentred: Bool

    /// How much of the window's height lies beneath the top of a new chat's composer.
    private static let roomBeneathNewChat = 0.56

    @State private var footerHeight: CGFloat = 0
    @State private var fullHeight: CGFloat = 0

    func body(content: Content) -> some View {
        content
            // Kept to its own width, so nothing spills over a list beside it, but open at the head and the foot, so
            // the conversation can scroll on beneath the header, the composer and the edges of the screen.
            .mask {
                Rectangle()
                    .padding(.vertical, -HearthSize.scrollUnderReach)
            }
            .floatingBottomBar {
                ChatFooter(presenter: presenter)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { footerHeight = $0 }
                    // A new chat's composer begins a little above the middle, the greeting resting on it, which leaves
                    // the room beneath it that its menus drop into.
                    .padding(.bottom, isCentred ? max(0, fullHeight * Self.roomBeneathNewChat - footerHeight) : 0)
            }
            .floatingTopBar { ChatHeader(presenter: presenter) }
            // Measured with the bars on, so that it is the chat's whole height whatever the bars take of it.
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { fullHeight = $0 }
    }
}
