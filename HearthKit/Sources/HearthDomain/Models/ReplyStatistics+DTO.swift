import Foundation
import HearthData

public extension ReplyStatistics {
    /// The figures on the last piece of a streamed reply; `nil` for a piece that carries none, as every piece
    /// before the last does, and as the last does from a server that does not report them.
    init?(from chunk: OllamaChatChunkDTO) {
        self.init(
            outputTokens: chunk.evalCount,
            generationSeconds: chunk.evalDurationNanoseconds.map { Double($0) / 1_000_000_000 },
            promptTokens: chunk.promptEvalCount
        )
        if isEmpty {
            return nil
        }
    }

    /// The figures from their synced form; `nil` when it holds none a server reported.
    init?(from dto: ReplyStatisticsDTO) {
        self.init(
            outputTokens: dto.outputTokens,
            generationSeconds: dto.generationSeconds,
            promptTokens: dto.promptTokens,
            firstWordSeconds: dto.firstWordSeconds
        )
        if isEmpty {
            return nil
        }
    }
}

public extension ReplyStatisticsDTO {
    init(from statistics: ReplyStatistics) {
        self.init(
            outputTokens: statistics.outputTokens,
            generationSeconds: statistics.generationSeconds,
            promptTokens: statistics.promptTokens,
            firstWordSeconds: statistics.firstWordSeconds
        )
    }
}
