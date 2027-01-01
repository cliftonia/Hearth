import HearthDomain
import SwiftUI

/// The button under the last reply that asks another model the same question: a menu of the models in the
/// groups the model picker lists them in, with the chat's own model marked. Choosing one asks it.
struct AnotherModelMenu: View {
    /// What the menu lists and does.
    struct Configuration {
        let models: [ChatModel]
        /// What the user named the custom cloud provider, which its group goes by.
        var customProviderName: String?
        /// The model the chat is held with, which is marked in the list.
        let chatModelID: ChatModel.ID?
        /// Asks the chosen model for another version of the reply.
        let askAction: (ChatModel) -> Void
    }

    let configuration: Configuration

    var body: some View {
        // Worked out once for the whole menu: a name for each model that no other in the list has.
        let labels = ModelName.labels(for: configuration.models, custom: configuration.customProviderName)
        return Menu {
            ForEach(ModelGrouper.groups(of: configuration.models)) { group in
                section(title: group.source.title(custom: configuration.customProviderName), models: group.models, labels: labels)
            }
        } label: {
            MessageActionGlyph(systemImage: "arrow.triangle.branch")
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(Strings.askAnotherModel)
        .largeContentLabel(Strings.askAnotherModel, systemImage: "arrow.triangle.branch")
    }

    /// One group of models under its heading; nothing for a group with no models.
    @ViewBuilder
    private func section(title: String, models: [ChatModel], labels: [ChatModel.ID: String]) -> some View {
        if !models.isEmpty {
            Section(title) {
                ForEach(models) { model in
                    Button(action: { askAction(model) }, label: {
                        // A symbol with no name is a fault in the system's symbol set, so only the chat's model has one.
                        if model.id == configuration.chatModelID {
                            Label(labels[model.id] ?? model.displayName, systemImage: "checkmark")
                            Text(Strings.chatModelMark)
                        } else {
                            Text(labels[model.id] ?? model.displayName)
                        }
                    })
                }
            }
        }
    }

    private func askAction(_ model: ChatModel) {
        Haptics.play(.selection)
        configuration.askAction(model)
    }
}
