import Foundation

/// A summary of the earlier part of a chat, and the message it is to be kept on.
public struct ContextCheckpoint: Sendable, Equatable {
    /// The first message still sent word for word; the summary covers everything before it.
    public let messageID: Message.ID
    public let summary: String

    public init(messageID: Message.ID, summary: String) {
        self.messageID = messageID
        self.summary = summary
    }
}

// Summarising the older turns of a long chat, so that later requests need not carry all of it.
public extension ChatInteractor {
    /// Roughly how many tokens a message takes up when it is sent: its text with any attached files, and the
    /// pictures the user showed. It is the figure `ContextRoom` sizes a request by.
    static func estimatedTokens(of message: Message) -> Int {
        let text = PromptBuilder.text(of: message)
        return ContextRoom.tokens(characters: text.count, images: message.role == .user ? message.imagesJPEG.count : 0)
    }

    /// Summarises the older turns of the chat if it has grown long.
    ///
    /// Whether the chat is long is judged by what the chat's own model can take in, since it is that model the
    /// chat is sent to; the summary is written by `writer`, which may be another (`SideRequestRule`), and one
    /// request carries no more than the writer can take in. The request
    /// is not streamed, offers no tools and asks for no thinking. `nil` when the chat is short enough as it stands,
    /// when nothing older than its recent turns is left to summarise, or when the model wrote nothing.
    ///
    /// - Parameters:
    ///   - model: The model the chat is held with.
    ///   - writer: The model asked for the summary; left out, the chat's own.
    func contextCheckpoint(
        for history: [Message],
        model: ChatModel,
        writer: ChatModel? = nil,
        settings: ServerSettings
    ) async throws -> ContextCheckpoint? {
        let writer = writer ?? model
        let limit = await chat.contextLimit(settings.ollamaURL, model)
        // What one request carries must also fit the model that writes the summary, or its start would be dropped.
        let writerLimit = writer == model ? nil : await chat.contextLimit(settings.ollamaURL, writer)
        guard let plan = ChatCompactor.plan(for: history, limit: limit, writerLimit: writerLimit, estimate: Self.estimatedTokens) else {
            return nil
        }
        let prompt = PromptBuilder.summaryPrompt(of: plan.summarised, previous: plan.previousSummary)
        let summary = try await answer(to: prompt, model: writer, settings: settings).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !summary.isEmpty else {
            return nil
        }
        return ContextCheckpoint(messageID: plan.firstKeptID, summary: String(summary.prefix(PromptBuilder.maximumSummaryLength)))
    }
}
