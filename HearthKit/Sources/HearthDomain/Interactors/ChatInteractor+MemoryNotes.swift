import Foundation

// Two side requests about what is remembered: learning ways of working from one chat, and tidying the list.
public extension ChatInteractor {
    /// The ways of working a conversation shows, written by the model as notes beginning "How to"; empty when it
    /// finds none worth keeping, or none that is not already remembered.
    ///
    /// The request is not streamed, offers no tools and asks for no thinking. A long chat is sent as its requests
    /// are: from the message its summary is kept on, and without its pictures.
    func lessons(from history: [Message], memories: [Memory], model: ChatModel, settings: ServerSettings) async throws -> [String] {
        let sent = ChatCompactor.sent(of: history).messages
        let prompt = PromptBuilder.lessonsPrompt(of: sent, memories: memories)
        return MemoryLessons().notes(from: try await answer(to: prompt, model: model, settings: settings), existing: memories)
    }

    /// What the model proposes to change to make the list of memories tidier; `nil` when its answer is refused or
    /// would change nothing. Nothing is changed here.
    ///
    /// The request is not streamed, offers no tools and asks for no thinking.
    func tidyPlan(for memories: [Memory], model: ChatModel, settings: ServerSettings) async throws -> MemoryTidyPlan? {
        let prompt = PromptBuilder.tidyPrompt(of: memories)
        let tidy = MemoryTidy()
        return tidy.notes(from: try await answer(to: prompt, model: model, settings: settings), current: memories)
            .flatMap { tidy.plan(for: $0, current: memories) }
    }
}
