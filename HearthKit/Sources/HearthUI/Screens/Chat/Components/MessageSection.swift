import HearthDomain
import SwiftUI

/// One message in the chat: the user's in a bubble, the assistant's as open text with its extras.
struct MessageSection: View {
    private static let bubbleRadii = RectangleCornerRadii(
        topLeading: HearthRadius.bubble,
        bottomLeading: HearthRadius.bubble,
        bottomTrailing: HearthRadius.bubbleTail,
        topTrailing: HearthRadius.bubble
    )
    /// Keeps a long message of the user's from reaching the leading edge, so it still reads as theirs.
    private static let bubbleLeadingInset: CGFloat = 48

    let message: Message
    let isStreaming: Bool
    let isSpeaking: Bool
    /// What the web is being searched for while this reply is on its way.
    let searchingQuery: String?
    /// What the picture server is doing while this reply is on its way.
    let pictureStatus: String?
    /// What research is doing while this reply, a report, is on its way.
    let researchStatus: String?
    /// Each action is `nil` when it does not apply to this message, and its button is then left out.
    let speakAction: (() -> Void)?
    let editAction: (() -> Void)?
    let retryAction: (() -> Void)?
    /// Puts the message's words on the clipboard.
    let copyAction: () -> Void
    /// Shows the version of the reply the given number of places on, for a reply that was asked for more than
    /// once: one for the next, minus one for the one before.
    let versionAction: ((Int) -> Void)?
    /// Opens the piece of work at the given place among this reply's pieces in the canvas.
    let canvasAction: (Int) -> Void
    /// Adds a picture to the photo library, answering whether it was added.
    let savePictureAction: (Data) async -> Bool
    /// Where the message stands among the versions of the chat that editing left at this point, counting from
    /// zero; `nil` when it is the only one, and nothing is then shown for it.
    var threadVersion: (index: Int, count: Int)?
    /// Whether another of those versions may be shown at this moment.
    var canSwitchThreadVersion = true
    /// Shows the version of the chat the given number of places on: one for the next, minus one for the one before.
    var threadVersionAction: (Int) -> Void = { _ in }

    /// What asking another model for this reply needs; `nil` when it cannot be asked for, and the menu is left out.
    var anotherModel: AnotherModelMenu.Configuration?
    /// Sets two versions of the reply beside each other; `nil` when there are not two to compare.
    var compareAction: (() -> Void)?
    /// The model that wrote the version shown, for a reply whose versions are by more than one model.
    var versionModelName: String?
    /// Bookmarks the message, or takes its bookmark away.
    var bookmarkAction: () -> Void = {}

    @State private var copyCount = 0
    /// Whether the line of the reply's speed and size is open under its actions.
    @State private var isShowingStatistics = false
    @Environment(\.locale) private var locale

    var body: some View {
        switch message.role {
        case .user:
            userBubble
        case .assistant:
            assistantReply
        }
    }

    // MARK: The user's message

    private var userBubble: some View {
        VStack(alignment: .trailing, spacing: HearthSpacing.s6) {
            // Each offers the bubble's menu, so that a message sent without words can be bookmarked too.
            if !message.imagesJPEG.isEmpty {
                PhotoStrip(imagesJPEG: message.imagesJPEG, sideLength: 96, removeAction: nil)
                    .contextMenu { userMenu }
            }
            if !message.documents.isEmpty {
                DocumentStrip(documents: message.documents, removeAction: nil)
                    .contextMenu { userMenu }
            }
            if !message.text.isEmpty {
                Text(message.text)
                    .font(.hearth(.body))
                    .foregroundStyle(HearthColor.ink)
                    .padding(.horizontal, HearthSpacing.s14)
                    .padding(.vertical, HearthSpacing.s10)
                    .background(HearthColor.bubble, in: UnevenRoundedRectangle(cornerRadii: Self.bubbleRadii, style: .continuous))
                    .contentShape(.contextMenuPreview, UnevenRoundedRectangle(cornerRadii: Self.bubbleRadii, style: .continuous))
                    .contextMenu { userMenu }
            }
            threadVersionStepper
        }
        // The mark of a bookmarked message stands beside it, in the room kept clear at the leading edge.
        .overlay(alignment: .topLeading) {
            Image(systemName: "bookmark.fill")
                .font(.hearth(.caption))
                .foregroundStyle(HearthColor.pine)
                .alignmentGuide(.leading) { $0.width + HearthSpacing.s6 }
                .padding(.top, HearthSpacing.s10)
                .opacity(message.isBookmarked ? 1 : 0)
                .accessibilityLabel(Strings.bookmarked)
                .accessibilityHidden(!message.isBookmarked)
        }
        .padding(.leading, Self.bubbleLeadingInset)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    // MARK: The assistant's reply

    private var assistantReply: some View {
        // Listed under the reply and again behind the button beside its actions, so they are numbered once.
        let sources = SourceViewConfiguration.list(from: message.sources)
        return VStack(alignment: .leading, spacing: HearthSpacing.s12) {
            if !message.thinking.isEmpty {
                ThinkingSection(thinking: message.thinking, seconds: message.thinkingSeconds, isActive: isStreaming && message.text.isEmpty)
            }
            if message.text.isEmpty, message.thinking.isEmpty, isStreaming, searchingQuery == nil, pictureStatus == nil, researchStatus == nil {
                WritingIndicator()
            }
            if let pictureStatus, isStreaming {
                Label(pictureStatus, systemImage: "paintbrush")
                    .font(.hearth(.footnote))
                    .foregroundStyle(HearthColor.mute)
            }
            // The steps of research show until the report itself begins to arrive.
            if let researchStatus, isStreaming, message.text.isEmpty {
                Label(researchStatus, systemImage: "text.magnifyingglass")
                    .font(.hearth(.footnote))
                    .foregroundStyle(HearthColor.mute)
            }
            if let pictureJPEG = message.imagesJPEG.first {
                PictureSection(pictureJPEG: pictureJPEG) { await savePictureAction(pictureJPEG) }
            }
            if let searchingQuery, isStreaming {
                Label(Strings.searching(for: searchingQuery), systemImage: "globe")
                    .font(.hearth(.footnote))
                    .foregroundStyle(HearthColor.mute)
                    .lineLimit(2)
            }
            // Once the reply is written, the line stays to say the web was searched for it.
            if !sources.isEmpty, !message.isResearch, !isStreaming {
                ReplySearchedLine(sources: sources)
            }
            if !message.text.isEmpty, message.imagesJPEG.isEmpty {
                ReplyBodySection(markdown: message.text, isStreaming: isStreaming, openAction: canvasAction)
            }
            // Under a picture the text is only a note on how it was made.
            if !message.text.isEmpty, !message.imagesJPEG.isEmpty {
                Text(message.text)
                    .font(.hearth(.footnote))
                    .foregroundStyle(HearthColor.mute)
            }
            // A report lists its sources in full once it is finished, when their numbers are settled.
            if !sources.isEmpty, message.isResearch, !isStreaming {
                ResearchSourcesSection(sources: sources)
            }
            // An ordinary reply that searched the web lists its first few pages; the button beside its actions opens them all.
            if !sources.isEmpty, !message.isResearch, !isStreaming {
                ReplySourcesSection(sources: sources)
            }
            // The passages of the project's files the reply cited, each opening the passage itself.
            if !message.documentSources.isEmpty, !isStreaming {
                ReplyFilesSection(sources: FileSourceViewConfiguration.list(from: message.documentSources))
            }
            // The actions keep their place while a reply streams, so the text above does not jump when it ends.
            VStack(alignment: .leading, spacing: 0) {
                actions(sources: sources)
                ReplyStatisticsLine(parts: statistics)
                    .folded(!isShowingStatistics || statistics.isEmpty)
            }
            .opacity(isStreaming || message.text.isEmpty ? 0 : 1)
            .accessibilityHidden(isStreaming || message.text.isEmpty)
            .animation(.snappy, value: isShowingStatistics)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// How fast and how long the reply was, as far as the server said. A report and a picture are made by other
    /// means than one reply from a chat model, and show nothing.
    private var statistics: ReplyStatisticsFormatter.Parts {
        let isPlainReply = !message.isResearch && message.imagesJPEG.isEmpty
        return ReplyStatisticsFormatter(locale: locale).parts(for: isPlainReply ? message.statistics : nil)
    }

    /// The arrows between the versions of the chat from this message on, where it was edited and sent again.
    @ViewBuilder private var threadVersionStepper: some View {
        if let threadVersion {
            VersionStepper(
                index: threadVersion.index,
                count: threadVersion.count,
                isEnabled: canSwitchThreadVersion,
                stepAction: threadVersionAction
            )
        }
    }

    /// What a long press on the user's bubble offers.
    @ViewBuilder private var userMenu: some View {
        if !message.text.isEmpty {
            Button(action: copy) {
                Label(Strings.copy, systemImage: "doc.on.doc")
            }
        }
        if let editAction {
            Button(action: editAction) {
                Label(Strings.edit, systemImage: "pencil")
            }
        }
        Button(action: bookmarkAction) {
            Label(bookmarkLabel, systemImage: message.isBookmarked ? "bookmark.slash" : "bookmark")
        }
    }

    /// What the bookmark's button does at this moment, in words.
    private var bookmarkLabel: String {
        message.isBookmarked ? Strings.removeBookmark : Strings.bookmark
    }

    /// Copies the words, and says with a tap that it has.
    private func copy() {
        copyAction()
        copyCount += 1
    }

    /// The row of buttons under a finished reply, ending in the way to its sources where it has any.
    private func actions(sources: [SourceViewConfiguration]) -> some View {
        HStack(spacing: HearthSpacing.s4) {
            // A picture has its own ways to be kept, and its note is not worth copying or reading out.
            if message.imagesJPEG.isEmpty {
                textActions
            }
            // Filled and in the accent colour while the reply is bookmarked, which is also how it is told apart.
            MessageActionButton(
                systemImage: message.isBookmarked ? "bookmark.fill" : "bookmark",
                label: bookmarkLabel,
                tint: message.isBookmarked ? HearthColor.pine : HearthColor.mute,
                action: bookmarkAction
            )
            .accessibilityAddTraits(message.isBookmarked ? .isSelected : [])
            if let retryAction {
                actionButton(systemImage: "arrow.counterclockwise", label: Strings.tryAgain, action: retryAction)
            }
            if let anotherModel {
                AnotherModelMenu(configuration: anotherModel)
            }
            if let versionAction, message.versionCount > 1 {
                VersionStepper(index: message.versionIndex, count: message.versionCount, modelName: versionModelName, stepAction: versionAction)
            }
            if let compareAction {
                actionButton(systemImage: "rectangle.split.2x1", label: Strings.compareVersions, action: compareAction)
            }
            threadVersionStepper
            if !statistics.isEmpty {
                actionButton(systemImage: "info.circle", label: Strings.replyDetails) { isShowingStatistics.toggle() }
                    .accessibilityValue(isShowingStatistics ? Strings.expanded : Strings.collapsed)
            }
            if !sources.isEmpty {
                ReplySourcesButton(sources: sources)
                    .padding(.leading, HearthSpacing.s8)
            }
        }
        .haptic(.success, trigger: copyCount)
    }

    /// Copy, share and read aloud, for a reply made of words.
    @ViewBuilder private var textActions: some View {
        actionButton(systemImage: "doc.on.doc", label: Strings.copy, action: copy)
        // A share link draws its own button around the label, which takes no notice of the label's touch area, so
        // the link itself is given the plain style and the 44-point area.
        ShareLink(item: message.text) {
            Image(systemName: "square.and.arrow.up")
                .font(.hearth(.footnote))
                .iconGlyphSize()
                .foregroundStyle(HearthColor.mute)
                .frame(size: HearthSize.messageAction)
                .minimumHitTarget()
                .hoverHighlight(Capsule())
        }
        .buttonStyle(.plain)
        .minimumHitTarget()
        .accessibilityLabel(Strings.share)
        .largeContentLabel(Strings.share, systemImage: "square.and.arrow.up")
        if let speakAction {
            actionButton(
                systemImage: isSpeaking ? "stop.circle" : "speaker.wave.2",
                label: isSpeaking ? Strings.stopReading : Strings.readAloud,
                action: speakAction
            )
        }
    }

    private func actionButton(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        MessageActionButton(systemImage: systemImage, label: label, action: action)
    }
}
