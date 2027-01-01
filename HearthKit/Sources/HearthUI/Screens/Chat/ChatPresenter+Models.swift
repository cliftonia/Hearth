import Foundation
import HearthDomain

// What the models are called where one is chosen: in the pickers, in the menu that asks another model, and on the
// watch. And the cloud providers' keys, read again as the app comes to the front.
extension ChatPresenter {
    /// Reads again which cloud providers have a key, as the app comes to the front: a key the Keychain would not
    /// give up while the device was locked is there to read now. If one has come or gone, the providers not yet
    /// heard from are asked for their models, and the model chosen is settled again.
    func rereadCloudKeysAction() async {
        let cloud = dependencies.modelStore.cloud
        guard cloud.rereadKeys() else {
            return
        }
        await cloud.refresh(onlyMissing: true)
        selectAvailableModel()
    }

    /// What each listed model is called where models are chosen, by its identifier. No two read alike: models that
    /// share a short name are told apart by where they are found (`ModelNamer`).
    var modelLabels: [ChatModel.ID: String] {
        ModelName.labels(for: models, custom: customProviderName)
    }
}

extension ModelName {
    /// The name as it is shown: with where the model is found after it, when that is needed to tell it apart.
    ///
    /// - Parameter custom: What the user named the custom cloud provider.
    func label(custom: String?) -> String {
        source.map { "\(name) · \($0.title(custom: custom))" } ?? name
    }

    /// What each of the models is called where models are chosen, by its identifier.
    static func labels(for models: [ChatModel], custom: String?) -> [ChatModel.ID: String] {
        ModelNamer.names(for: models).mapValues { $0.label(custom: custom) }
    }
}
