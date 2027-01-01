import Foundation
import HearthData

public extension ChatTransport {
    /// The user's own Ollama server. The endpoint's key is not used: the server asks for none.
    static func ollama(service: OllamaService = OllamaService()) -> ChatTransport {
        let contexts = ContextRoomCache { baseURL, model in
            let shown = try await service.showModel(baseURL: baseURL, name: model.rawValue)
            return ModelContext(limit: shown.contextLength, fixed: shown.fixedContextLength)
        }
        return ChatTransport(
            fetchModels: { endpoint in
                try await service.fetchModels(baseURL: endpoint.baseURL).compactMap(ChatModel.init(from:))
            },
            streamChat: { endpoint, request in
                AsyncThrowingStream { continuation in
                    let task = Task {
                        do {
                            let baseURL = endpoint.baseURL
                            let room = await contexts.room(for: request, on: baseURL)
                            let chunks = service.streamChat(baseURL: baseURL, request: OllamaChatRequestDTO(from: request, stream: true, room: room))
                            for try await chunk in chunks {
                                if let thinking = chunk.message?.thinking, !thinking.isEmpty {
                                    continuation.yield(.thinking(thinking))
                                }
                                if let text = chunk.message?.content, !text.isEmpty {
                                    continuation.yield(.text(text))
                                }
                                for call in chunk.message?.toolCalls ?? [] {
                                    if let delta = ChatDelta(from: call) {
                                        continuation.yield(delta)
                                    }
                                }
                                if let statistics = ReplyStatistics(from: chunk) {
                                    continuation.yield(.statistics(statistics))
                                }
                            }
                            continuation.finish()
                        } catch {
                            continuation.finish(throwing: error)
                        }
                    }
                    continuation.onTermination = { _ in task.cancel() }
                }
            },
            complete: { endpoint, request in
                let room = await contexts.room(for: request, on: endpoint.baseURL)
                let chunk = try await service.chat(baseURL: endpoint.baseURL, request: OllamaChatRequestDTO(from: request, stream: false, room: room))
                return chunk.message?.content ?? ""
            },
            contextLimit: { endpoint, model in
                await contexts.limit(of: model.id, on: endpoint.baseURL)
            }
        )
    }
}
