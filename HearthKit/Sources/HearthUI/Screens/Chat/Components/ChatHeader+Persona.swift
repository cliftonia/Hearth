import SwiftUI

// What marks a chat that was given a persona, beneath an iPhone's or an iPad's bar as the project's name is.
extension ChatHeader {
    /// The name of the persona the chat uses, so that it is plain which chat answers in which role. It takes no
    /// room when the chat has none.
    var personaMark: some View {
        let name = presenter.chatPersona?.name
        return HStack(spacing: HearthSpacing.s4) {
            Image(systemName: PersonaSymbol.name)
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
        .accessibilityLabel(Strings.chatPersona(name ?? ""))
        .folded(name == nil)
        .animation(.snappy, value: name)
    }
}
