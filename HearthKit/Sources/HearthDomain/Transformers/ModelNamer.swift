import Foundation

/// What a model is called where models are listed for choosing: its short name, and where it is found when the
/// short name alone would not tell it from another.
public struct ModelName: Sendable, Equatable {
    /// The model's name: the short one, or the whole of it as its source knows it when another model of the same
    /// source shares the short one.
    public let name: String
    /// Where the model is found, given only when a model elsewhere goes by the same short name.
    public let source: ModelGroup.SourceKind?

    public init(name: String, source: ModelGroup.SourceKind? = nil) {
        self.name = name
        self.source = source
    }
}

/// Names the models of a list so that no two read alike. Two providers may offer a model of the same name, and
/// one provider two models whose names end alike; a list that showed both by the short name could not be chosen
/// from, by eye or by the watch.
public enum ModelNamer {
    /// A name for each model of the list, by its identifier.
    public static func names(for models: [ChatModel]) -> [ChatModel.ID: ModelName] {
        let alike = Dictionary(grouping: models, by: \.displayName)
        var names: [ChatModel.ID: ModelName] = [:]
        for model in models {
            let source = ModelGroup.SourceKind(of: model)
            let others = (alike[model.displayName] ?? []).filter { $0.id != model.id }
            let isSharedWithin = others.contains { ModelGroup.SourceKind(of: $0) == source }
            let isSharedElsewhere = others.contains { ModelGroup.SourceKind(of: $0) != source }
            names[model.id] = ModelName(
                name: isSharedWithin ? ModelAddress(id: model.id).name : model.displayName,
                source: isSharedElsewhere ? source : nil
            )
        }
        return names
    }
}
