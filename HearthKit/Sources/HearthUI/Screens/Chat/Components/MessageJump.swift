import HearthDomain
import SwiftUI

/// Carries out a request to show one message of the conversation, as choosing a bookmark makes, or choosing a chat
/// that a search found a message in: the conversation scrolls to the message, and the message is marked for a moment.
///
/// The request is taken from the presenter as it is carried out, so the same message can be asked for again.
struct MessageJump: ViewModifier {
    /// How long the message stays marked once it has been scrolled to.
    private static let highlightDuration: Duration = .milliseconds(1500)

    let presenter: ChatPresenter
    let proxy: ScrollViewProxy
    /// Whether the conversation rests at its latest message. Where the system reports how far the conversation is
    /// scrolled, that decides it, the scroll to the message included. Where it does not, going to any message but
    /// the last leaves the foot, so a reply on its way is no longer followed down the screen and the message asked
    /// for stays in sight.
    @Binding var isAtFoot: Bool
    /// The message that is marked; `nil` again once its moment has passed.
    @Binding var highlightedID: Message.ID?

    /// Whether the system reports how far the conversation is scrolled, as `tracksScrollFoot` needs.
    static var isFootTracked: Bool {
        if #available(iOS 18, macCatalyst 18, *) {
            true
        } else {
            false
        }
    }

    /// Whether going to a message is to be noted as leaving the conversation's foot: only where nothing tracks the
    /// foot, and only for a message other than the last, which is the foot itself.
    static func leavesFoot(for id: Message.ID, in messages: [Message], isFootTracked: Bool) -> Bool {
        !isFootTracked && messages.last?.id != id
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: presenter.viewModel.scrollRequestID) {
                guard let id = presenter.takeScrollRequest() else {
                    return
                }
                highlightedID = id
                // Whatever else this change sets the conversation doing comes first: a chat that was opened for the
                // message has only now taken the screen, and a list of messages that changed scrolls to its foot.
                Task { @MainActor in
                    if Self.leavesFoot(for: id, in: presenter.viewModel.conversation.messages, isFootTracked: Self.isFootTracked) {
                        isAtFoot = false
                    }
                    withAnimation(.snappy) {
                        proxy.scrollTo(id, anchor: .top)
                    }
                }
            }
            // Asking for another message meanwhile starts the moment afresh for that one.
            .task(id: highlightedID) {
                guard highlightedID != nil else {
                    return
                }
                try? await Task.sleep(for: Self.highlightDuration)
                if !Task.isCancelled {
                    highlightedID = nil
                }
            }
    }
}

extension View {
    /// Marks a message that was just scrolled to with a soft ground behind it, which fades once its moment has passed.
    func jumpHighlight(_ isHighlighted: Bool) -> some View {
        background {
            RoundedRectangle(cornerRadius: HearthRadius.bubble, style: .continuous)
                .fill(HearthColor.pineSoft)
                .padding(-HearthSpacing.s8)
                .opacity(isHighlighted ? 1 : 0)
                .animation(.easeOut, value: isHighlighted)
                .accessibilityHidden(true)
        }
    }
}
