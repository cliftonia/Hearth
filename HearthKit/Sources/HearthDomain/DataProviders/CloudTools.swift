import Foundation
import HearthData

// How a cloud provider's model is offered the app's tools, and how what it asks for is read. Each provider has its
// own way of writing a call down and of having it shown back with its result, some of them signed. None of that is
// kept: a result is given in plain words as the user's message, which every one of them takes.

extension ChatRequest {
    /// The tools offered in this request; `nil` when there are none or the model cannot call tools.
    var tools: [OllamaToolDTO]? {
        guard model.canUseTools else {
            return nil
        }
        let tools = (isWebSearchOffered ? [OllamaToolDTO.webSearch] : []) + (isMemoryOffered ? OllamaToolDTO.memory : [])
        return tools.isEmpty ? nil : tools
    }
}

extension PromptMessage {
    /// The message as a provider is sent it; `nil` for one with nothing in it, as when all a model did was call a
    /// tool. What a tool found is given as the user's, and says that the user did not write it.
    var forCloud: PromptMessage? {
        guard role == .tool else {
            return text.isEmpty && (role != .user || imagesJPEG.isEmpty) ? nil : self
        }
        let tool = memoryRequest.map { OllamaToolCallDTO(from: $0).function.name } ?? OllamaToolDTO.webSearchName
        return PromptMessage(role: .user, text: "This is the result of your \(tool) call. The user did not write it.\n\n\(text)")
    }

    /// The pictures as a provider is sent them, which it takes from the user alone.
    var cloudImagesBase64: [String] {
        role == .user ? imagesJPEG.map { $0.base64EncodedString() } : []
    }
}

/// Puts a model's tool calls together from the pieces they arrive in: a piece that names a tool begins a call, and
/// each piece adds to the arguments of the call last begun.
struct ToolCallCollector {
    private var calls: [(name: String, arguments: String)] = []

    mutating func add(name: String?, arguments: String?) {
        if let name, !name.isEmpty {
            calls.append((name, ""))
        }
        if let arguments, let last = calls.indices.last {
            calls[last].arguments += arguments
        }
    }

    /// What the calls ask for. One cut short, or for a tool the app does not have, asks for nothing.
    var deltas: [ChatDelta] {
        calls.compactMap { call in
            guard let arguments = try? JSONDecoder().decode(OllamaToolArgumentsDTO.self, from: Data(call.arguments.utf8)) else {
                return nil
            }
            return ChatDelta(from: OllamaToolCallDTO(function: OllamaToolFunctionDTO(name: call.name, arguments: arguments)))
        }
    }
}
