import Foundation
import HearthCore

/// A chat found by a search, and the message in it that best answers the search, if a message does.
public struct ChatSearchResult: Hashable, Sendable {
    public let conversationID: Conversation.ID
    /// The best-matching message of the chat's thread on screen; `nil` for a chat found by its title alone.
    public let match: ChatSearchMatch?
    /// The tag of the chat that answers the search, as the chat spells it; `nil` for a chat none of whose tags does.
    public let tag: String?

    public init(conversationID: Conversation.ID, match: ChatSearchMatch?, tag: String? = nil) {
        self.conversationID = conversationID
        self.match = match
        self.tag = tag
    }
}

/// Which chats a search is made among: every chat, or those of one project, of one tag, or of both.
///
/// The chats are read once for all of them (`ChatSearchIndex`) and narrowed as they are searched, so that looking
/// at a project or a tag, or letting it go, does not have them read again.
public struct ChatSearchScope: Hashable, Sendable {
    /// The project whose chats alone are wanted; `nil` for every chat.
    public let projectID: Project.ID?
    /// What tells the tag whose chats alone are wanted (`TagRule.key`); `nil` for every chat.
    private let tagKey: String?

    /// - Parameter tag: The tag whose chats alone are wanted, in any spelling; `nil` for every chat.
    public init(projectID: Project.ID? = nil, tag: String? = nil) {
        self.projectID = projectID
        tagKey = tag.map(TagRule.key)
    }

    /// Whether a chat is among those wanted.
    func holds(_ conversation: Conversation) -> Bool {
        (projectID == nil || conversation.projectID == projectID)
            && (tagKey.map { key in conversation.tags.contains { TagRule.key($0) == key } } ?? true)
    }
}

/// The message that best answers a search in one chat.
public struct ChatSearchMatch: Hashable, Sendable {
    public let messageID: Message.ID
    /// Who wrote the message.
    public let role: MessageRole
    /// The line of the message to show.
    public let snippet: ChatSearchSnippet

    public init(messageID: Message.ID, role: MessageRole, snippet: ChatSearchSnippet) {
        self.messageID = messageID
        self.role = role
        self.snippet = snippet
    }
}

/// Every chat's title, tags and messages, read once and kept in memory in a form a search is quick over.
///
/// Each title, each chat's tags together and each message is a text of its own, scored against the words searched
/// for as `WordRanking` scores (BM25). A chat is ranked first by how many of the words it holds anywhere, then by
/// its title's score three times over, its tags' twice over and its best message's score added together, then by
/// how lately it was active. Not every word
/// need be there. A word matches any word that begins with it, whatever the case or accents (`ChatSearchWords`).
/// Chinese and Japanese typed as a run of characters must be in the chat as that run. When no chat is found that
/// way, the chats that hold what was typed as it stands are given, the most lately active first, so that part of
/// a word, a symbol or writing without spaces between words is found too.
///
/// Only the thread on screen is read: versions of a chat that were set aside are not, so that a message found is
/// one the chat shows when it is opened. A message's reasoning, pictures and files are not read either.
struct ChatSearchIndex: Sendable {
    /// How much more a word in a chat's title counts than one in a message.
    static let titleWeight = 3.0
    /// How much more a word in one of a chat's tags counts than one in a message: less than one in its title.
    static let tagWeight = 2.0
    /// The most of one message that is read, in characters; what follows in a longer one is not searched.
    static let messageLimit = 20_000
    /// The most message text read in all, in UTF-8 bytes, the most lately active chats first. Chats beyond it
    /// are found by their titles alone.
    static let textBudget = 16_000_000
    /// The most words of a search that are gone by; any more are left out.
    static let termLimit = 8
    /// The most chats a search gives.
    static let resultLimit = 100

    /// One text: a chat's title, its tags, or one of its messages.
    private struct Document {
        let chat: Int32
        /// The message's place in the chat's thread; `titlePlace` for the title and `tagsPlace` for the tags.
        let message: Int32
        /// How many words the text holds.
        let length: Int32
    }

    /// How often one text says one word.
    private struct Posting {
        let document: Int32
        let count: Int32
    }

    /// What a search has found in one chat.
    private struct Tally {
        /// The words of the search found in the chat, one bit for each.
        var words: UInt = 0
        var titleScore = 0.0
        var tagScore = 0.0
        var bestScore = 0.0
        /// The place of the best-matching message; `nil` while none has matched.
        var bestMessage: Int32?

        /// What the chat is ranked by: its title's score and its tags', each weighted, and its best message's.
        var score: Double {
            ChatSearchIndex.titleWeight * titleScore + ChatSearchIndex.tagWeight * tagScore + bestScore
        }

        /// Takes in the score of one of the chat's texts. Of two messages that score alike, the earlier is the best.
        mutating func note(_ score: Double, of message: Int32) {
            if message == ChatSearchIndex.titlePlace {
                titleScore = score
            } else if message == ChatSearchIndex.tagsPlace {
                tagScore = score
            } else if bestMessage.map({ score > bestScore || (score == bestScore && message < $0) }) ?? true {
                bestScore = score
                bestMessage = message
            }
        }
    }

    private static let titlePlace: Int32 = -1
    private static let tagsPlace: Int32 = -2

    private let conversations: [Conversation]
    private let documents: [Document]
    /// Every word of every text, in order, so that the words beginning alike stand together.
    private let vocabulary: [String]
    /// The texts that hold each word of `vocabulary`, in the order the texts were read.
    private let postings: [[Posting]]
    private let averageLength: Double

    /// Reads the chats.
    ///
    /// - Parameter textBudget: The most message text to read, in UTF-8 bytes.
    init(conversations: [Conversation], textBudget: Int = ChatSearchIndex.textBudget) {
        var documents: [Document] = []
        var places: [String: Int] = [:]
        var lists: [[Posting]] = []
        var wordCount = 0
        var room = textBudget
        let read = { (text: String, chat: Int, message: Int32) in
            let words = ChatSearchWords.words(in: text)
            guard !words.isEmpty else {
                return
            }
            var counts: [Int: Int32] = [:]
            for word in words {
                let place = places[word] ?? lists.count
                if place == lists.count {
                    places[word] = place
                    lists.append([])
                }
                counts[place, default: 0] += 1
            }
            counts.forEach { lists[$0.key].append(Posting(document: Int32(documents.count), count: $0.value)) }
            documents.append(Document(chat: Int32(chat), message: message, length: Int32(words.count)))
            wordCount += words.count
        }
        // The most lately active chats are read first, so that they are the ones read in full if room runs out.
        for chat in conversations.indices.sorted(by: { conversations[$0].updatedAt > conversations[$1].updatedAt }) {
            read(conversations[chat].title, chat, Self.titlePlace)
            read(conversations[chat].tags.joined(separator: " "), chat, Self.tagsPlace)
            for (place, message) in conversations[chat].messages.enumerated() where room > 0 && !message.text.isEmpty {
                let text = Self.searched(message.text)
                room -= text.utf8.count
                read(text, chat, Int32(place))
            }
        }
        let ordered = places.sorted { $0.key < $1.key }
        self.conversations = conversations
        self.documents = documents
        vocabulary = ordered.map(\.key)
        postings = ordered.map { lists[$0.value] }
        averageLength = max(Double(wordCount) / Double(max(documents.count, 1)), 1)
    }

    /// The part of a message that is searched: all of it, or the beginning of a very long one.
    static func searched(_ text: String) -> String {
        // No text has more characters than bytes, so most are passed without being counted.
        text.utf8.count <= messageLimit ? text : String(text.unicodeScalars.prefix(messageLimit))
    }

    // MARK: Searching

    /// The chats that answer the query, best first, each with its best-matching message: those that hold any of
    /// its words, or failing any, those that hold it as it was typed. Nothing for a query with nothing in it.
    ///
    /// - Parameters:
    ///   - scope: The project or the tag whose chats alone are wanted; every chat when left out.
    ///   - isCancelled: Asked from time to time while the chats are gone through one by one; the search stops
    ///     with what it has once it says so.
    func results(
        for query: String,
        in scope: ChatSearchScope = ChatSearchScope(),
        limit: Int = ChatSearchIndex.resultLimit,
        isCancelled: () -> Bool = { false }
    ) -> [ChatSearchResult] {
        let ranked = rankedResults(for: query, in: scope, limit: limit)
        return ranked.isEmpty ? containingResults(for: query, in: scope, limit: limit, isCancelled: isCancelled) : ranked
    }

    /// The chats that hold any of the words of the query, best first.
    private func rankedResults(for query: String, in scope: ChatSearchScope, limit: Int) -> [ChatSearchResult] {
        let terms = ChatSearchWords.terms(of: query, limit: Self.termLimit)
        let runs = ChatSearchWords.unspacedRuns(in: query)
        var scores: [Int32: Double] = [:]
        var tallies: [Int32: Tally] = [:]
        // Each text's score is summed in the order of the words, so that it is the same wherever it is worked out.
        for (place, term) in terms.enumerated() {
            let counts = occurrences(of: term)
            let rarity = WordRanking.rarity(holders: counts.count, among: documents.count)
            for (document, count) in counts {
                let length = Int(documents[Int(document)].length)
                scores[document, default: 0] += WordRanking.score(count: Int(count), length: length, averageLength: averageLength, rarity: rarity)
                tallies[documents[Int(document)].chat, default: Tally()].words |= 1 << UInt(place)
            }
        }
        for (place, score) in scores {
            let document = documents[Int(place)]
            tallies[document.chat]?.note(score, of: document.message)
        }
        let found = tallies
            .filter { scope.holds(conversations[Int($0.key)]) }
            .sorted { isOrdered($0, before: $1) }
            .lazy
            .filter { holds(runs, in: conversations[Int($0.key)]) }
            .prefix(limit)
        return found.map { result(for: $0.value, in: conversations[Int($0.key)], terms: terms, runs: runs) }
    }

    /// The chats whose title or thread on screen holds the query as it was typed, whatever the case or accents, or
    /// one of whose tags begins with it, the most lately active first, each with the first of its messages that
    /// holds it and the tag that begins with it, where there is either. White space counts as it
    /// does in the line shown: any run of spaces and line breaks, typed or in the chat, is one space, so words
    /// typed a space apart are found a line apart. Of a message, the part the words are read from is looked at.
    private func containingResults(for query: String, in scope: ChatSearchScope, limit: Int, isCancelled: () -> Bool) -> [ChatSearchResult] {
        let needle = query.collapsingWhitespace
        var results: [ChatSearchResult] = []
        guard !needle.isEmpty else {
            return results
        }
        let contains = { (text: String) in text.range(of: needle, options: ChatSearchWords.folding) != nil }
        let latestFirst = conversations.sorted { ($0.updatedAt, $1.id.rawValue.uuidString) > ($1.updatedAt, $0.id.rawValue.uuidString) }
        for conversation in latestFirst where scope.holds(conversation) {
            guard results.count < limit, !isCancelled() else {
                break
            }
            let tag = conversation.tags.first { $0.range(of: needle, options: ChatSearchWords.folding.union(.anchored)) != nil }
            // A message that holds what was typed is given even where a tag begins with it: it can be jumped to.
            if let message = conversation.messages.first(where: { contains(Self.searched($0.text).collapsingWhitespace) }) {
                let snippet = ChatSearchSnippet(of: Self.searched(message.text), containing: needle)
                let match = ChatSearchMatch(messageID: message.id, role: message.role, snippet: snippet)
                results.append(ChatSearchResult(conversationID: conversation.id, match: match, tag: tag))
            } else if let tag {
                results.append(ChatSearchResult(conversationID: conversation.id, match: nil, tag: tag))
            } else if contains(conversation.title.collapsingWhitespace) {
                results.append(ChatSearchResult(conversationID: conversation.id, match: nil))
            }
        }
        return results
    }

    /// Whether a chat holds every one of the given runs of characters, each in its title, in a tag or in a message.
    private func holds(_ runs: [String], in conversation: Conversation) -> Bool {
        runs.allSatisfy { run in
            Self.holds([run], in: conversation.title) || conversation.tags.contains { Self.holds([run], in: $0) }
                || conversation.messages.contains { Self.holds([run], in: Self.searched($0.text)) }
        }
    }

    /// Whether a text holds every one of the given runs of characters.
    private static func holds(_ runs: [String], in text: String) -> Bool {
        runs.allSatisfy { text.range(of: $0, options: ChatSearchWords.folding) != nil }
    }

    /// How often each text says a word that answers the given word of the search.
    private func occurrences(of term: String) -> [Int32: Int32] {
        var counts: [Int32: Int32] = [:]
        // The first word of the vocabulary that does not come before the term: those that begin with it follow on.
        var place = vocabulary.partitioningIndex { $0 >= term }
        while place < vocabulary.count, ChatSearchWords.matches(vocabulary[place], term: term) {
            for posting in postings[place] {
                counts[posting.document, default: 0] += posting.count
            }
            place += 1
        }
        return counts
    }

    /// Whether one chat is listed before another: the one with more of the words, then the better score, then the
    /// more lately active, and last the identifier, so that every device lists alike.
    private func isOrdered(_ first: (key: Int32, value: Tally), before second: (key: Int32, value: Tally)) -> Bool {
        let firstChat = conversations[Int(first.key)]
        let secondChat = conversations[Int(second.key)]
        let firstRank = (first.value.words.nonzeroBitCount, first.value.score, firstChat.updatedAt)
        let secondRank = (second.value.words.nonzeroBitCount, second.value.score, secondChat.updatedAt)
        return firstRank == secondRank ? firstChat.id.rawValue.uuidString < secondChat.id.rawValue.uuidString : firstRank > secondRank
    }

    /// A chat that was found, with the message to show for it: the best-matching one, or, where runs of characters
    /// were typed and that message does not hold them, the first that does. A chat found by a tag is given with the
    /// first of its tags that holds a word of the search.
    private func result(for tally: Tally, in conversation: Conversation, terms: [String], runs: [String]) -> ChatSearchResult {
        let tag = tally.tagScore > 0 ? conversation.tags.first { tag in
            ChatSearchWords.words(in: tag).contains { word in terms.contains { ChatSearchWords.matches(word, term: $0) } }
        } : nil
        var place = tally.bestMessage.map(Int.init)
        if let best = place, !Self.holds(runs, in: Self.searched(conversation.messages[best].text)) {
            place = conversation.messages.firstIndex { Self.holds(runs, in: Self.searched($0.text)) }
        }
        let match = place.map { place in
            let message = conversation.messages[place]
            let snippet = ChatSearchSnippet(of: Self.searched(message.text), terms: terms)
            return ChatSearchMatch(messageID: message.id, role: message.role, snippet: snippet)
        }
        return ChatSearchResult(conversationID: conversation.id, match: match, tag: tag)
    }
}

private extension Array {
    /// The place of the first element the test passes, in an array where every element that fails it comes before
    /// every one that passes; the array's count if none passes.
    func partitioningIndex(where passes: (Element) -> Bool) -> Int {
        var low = 0
        var high = count
        while low < high {
            let middle = (low + high) / 2
            if passes(self[middle]) {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return low
    }
}
