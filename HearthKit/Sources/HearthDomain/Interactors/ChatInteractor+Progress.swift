import Foundation

// What a turn keeps count of while it runs: how far it has got, and the figures of the calls it made.
extension ChatInteractor {
    /// Where and how a turn searches the web.
    struct SearchSetup {
        let url: URL
        let isReadingPages: Bool
        let builder: PromptBuilder
        /// How many numbers the passages of reference files took before any result found now, which is numbered
        /// on from them.
        var numbersTaken = 0
    }

    /// What stays the same through every request of a turn: where the model is, and what it may be offered.
    struct Exchange {
        /// The server the model is on; `nil` for a model that is reached without one.
        let baseURL: URL?
        /// Whether the model may ask for web searches of its own accord.
        let isAutomatic: Bool
        /// Whether the model may change what it remembers, while nothing from the web is in the turn.
        let canRemember: Bool
        /// Where and how the searches it asks for are made; `nil` when there is nowhere to search.
        let search: SearchSetup?
    }

    /// The numbered passages of reference files a turn was given, from which the citations in its reply are told.
    struct Citations {
        /// The passages, in the order they were numbered; none for a turn given whole files, or no files.
        let passages: [DocumentPassage]
        /// The number the first passage was given: one more than the web results found before the turn began.
        let firstNumber: Int
        /// Whether the model was asked to cite, which a spoken reply is not.
        let isCited: Bool

        init(files: ProjectFiles, firstNumber: Int, style: ReplyStyle) {
            if case .passages(let passages) = files {
                self.passages = passages
            } else {
                passages = []
            }
            self.firstNumber = firstNumber
            isCited = style == .chat
        }

        /// How many numbers the passages took, whether or not the model was asked to cite them.
        var numbersTaken: Int { passages.count }

        /// The passages the reply cited; `nil` for a turn that was given none to cite.
        func sources(citedIn text: String) -> [DocumentSource]? {
            guard isCited, !passages.isEmpty else {
                return nil
            }
            return DocumentCitations.sources(citedIn: text, passages: passages, firstNumber: firstNumber)
        }
    }

    /// What the turn is given of its project's reference files. Files that fit the prompt's allowance are given
    /// whole. Longer ones are given as the passages nearest in meaning to what the user is asking, where
    /// searching by meaning can tell them; where it cannot, for whatever reason, the whole texts are handed over
    /// and the prompt chooses passages by their words, as it always did.
    func projectFiles(for turn: Turn) async -> ProjectFiles {
        guard let project = turn.project, !project.documents.isEmpty else {
            return .nothing
        }
        if project.isSearchedByPassage {
            let question = PromptBuilder.question(in: turn.history)
            if let passages = await files.nearestPassages(project, question), !passages.isEmpty {
                return .passages(passages)
            }
        }
        let texts = await files.texts(project)
        return texts.isEmpty ? .nothing : .texts(texts)
    }

    /// How far a turn has got: what has been said to the model, what has been found, and what allowance is used.
    struct Progress {
        var messages: [PromptMessage]
        var sources: [SearchSource]
        /// When the model was first asked, from which the wait for its first word is counted.
        let startedAt: Date
        var searchRounds = 0
        var memoryWrites = 0
        /// The server's figures for the calls made so far, summed.
        var statistics = ReplyStatistics()
        /// When the first word of the turn arrived.
        var firstWordAt: Date?

        /// Adds the figures of one more call to the model.
        mutating func count(_ asked: Asked) {
            statistics = statistics.adding(asked.statistics)
            firstWordAt = firstWordAt ?? asked.firstWordAt
        }

        /// The figures of the whole turn; `nil` when the server gave none.
        var finalStatistics: ReplyStatistics? {
            statistics.isEmpty ? nil : statistics.timed(firstWordSeconds: firstWordAt.map { $0.timeIntervalSince(startedAt) })
        }
    }

    /// What one call to the model came to: what it asked for, and how the call went.
    struct Asked {
        var searches: [SearchRequest] = []
        var memoryChanges: [MemoryRequest] = []
        var statistics = ReplyStatistics()
        var firstWordAt: Date?
    }

    /// Reports the figures of a turn that has finished. A turn that was stopped ends its stream quietly, and keeps
    /// no figures; nor does one the server gave none for.
    func reportStatistics(of progress: Progress, report: (Event) -> Void) throws {
        try Task.checkCancellation()
        if let statistics = progress.finalStatistics {
            report(.statistics(statistics))
        }
    }
}
