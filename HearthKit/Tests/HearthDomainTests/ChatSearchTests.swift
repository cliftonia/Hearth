import Foundation
@testable import HearthDomain
import Testing

/// Searching across the saved chats: which chats are found, in what order, and with which message.
struct ChatSearchTests {
    private static let moment = Date(timeIntervalSince1970: 1_800_000_000)

    /// A chat with the given title and messages, the user's and the app's by turns, all last active at one moment
    /// so that nothing but the words decides the order.
    private func chat(_ title: String, _ texts: [String] = [], project: Project.ID? = nil) -> Conversation {
        let messages = texts.enumerated().map { Message(role: $0.offset.isMultiple(of: 2) ? .user : .assistant, text: $0.element) }
        return Conversation(title: title, messages: messages, projectID: project, createdAt: Self.moment, updatedAt: Self.moment)
    }

    /// The titles of the chats a search finds, best first.
    private func titles(for query: String, in chats: [Conversation], project: Project.ID? = nil) -> [String] {
        let index = ChatSearchIndex(conversations: chats)
        return index.results(for: query, in: ChatSearchScope(projectID: project)).compactMap { result in chats.first { $0.id == result.conversationID }?.title }
    }

    // MARK: The order

    @Test func `a chat with the word in its title comes before one with it in a message, and shows no line`() throws {
        let titled = chat("Garden plans", ["Where shall we begin?", "With the soil."])
        let said = chat("Saturday", ["Is it wet out?", "The garden is very wet, and the garden path is under water."])
        let index = ChatSearchIndex(conversations: [said, titled, chat("Boat", ["Paint the hull."])])

        let found = index.results(for: "garden")

        #expect(found.map(\.conversationID) == [titled.id, said.id])
        #expect(found.first?.match == nil)
        #expect(found.last?.match?.messageID == said.messages[1].id)
        #expect(found.last?.match?.role == .assistant)
    }

    @Test func `a chat with more of the words comes before one that says a single word often`() throws {
        let chats = [
            chat("One", ["Tomato, tomato, tomato: nothing but tomato."]),
            chat("Both", ["A tomato soup for a cold day."]),
            chat("Neither", ["Bread and butter."])
        ]

        #expect(titles(for: "tomato soup", in: chats) == ["Both", "One"])
    }

    @Test func `a rare word counts for more than a common one`() throws {
        let common = (1...6).map { chat("Day \($0)", ["The weather was fine."]) }
        let chats = common + [chat("Fruit", ["The quince was fine."])]

        #expect(titles(for: "weather quince", in: chats).first == "Fruit")
    }

    @Test func `the commonest words are not searched for unless nothing else was typed`() {
        let chats = [chat("Notes", ["Where is the key?"]), chat("Plot", ["Dig over the garden."])]

        #expect(titles(for: "the garden", in: chats) == ["Plot"])
        #expect(titles(for: "the", in: chats).sorted() == ["Notes", "Plot"])
    }

    @Test func `a single letter typed after other words changes nothing, and by itself must be the whole word`() {
        let chats = [chat("Notes", ["Where is the key?"]), chat("Plot", ["Dig over the garden."]), chat("Sums", ["x is 4"])]

        #expect(ChatSearchWords.terms(of: "the g", limit: 8) == ["the"])
        #expect(titles(for: "the g", in: chats).sorted() == ["Notes", "Plot"])
        #expect(ChatSearchWords.terms(of: "it's", limit: 8) == ["it"])
        #expect(ChatSearchWords.terms(of: "garden s", limit: 8) == ["garden"])
        #expect(titles(for: "x", in: chats) == ["Sums"])
        #expect(titles(for: "x 4", in: chats) == ["Sums"])
    }

    @Test func `a word is found while it is still being typed`() {
        #expect(titles(for: "tom", in: [chat("Supper", ["Roast the tomatoes."]), chat("Boat", ["Paint the hull."])]) == ["Supper"])
    }

    @Test func `no more than eight words are searched for`() {
        let chats = [chat("Eighth", ["An iota of sense."]), chat("Ninth", ["The kappa in the river."])]

        #expect(titles(for: "alpha beta gamma delta epsilon zeta eta iota kappa", in: chats) == ["Eighth"])
        #expect(titles(for: "alpha beta gamma delta epsilon zeta eta kappa", in: chats) == ["Ninth"])
    }

    @Test func `chats that tie are listed most lately active first`() throws {
        let older = Conversation(title: "Older", messages: [Message(role: .user, text: "Prune the roses.")], updatedAt: Self.moment)
        let newer = Conversation(title: "Newer", messages: [Message(role: .user, text: "Prune the roses.")], updatedAt: Self.moment + 60)

        #expect(titles(for: "roses", in: [older, newer]) == ["Newer", "Older"])
    }

    // MARK: What is compared

    @Test func `case and accents make no difference`() throws {
        let chats = [chat("Breakfast", ["Un CAFÉ crème, s'il vous plaît."]), chat("Boat", ["Paint the hull."])]
        let index = ChatSearchIndex(conversations: chats)

        let found = index.results(for: "cafe CREME")

        #expect(found.map(\.conversationID) == [chats[0].id])
        #expect(emphasised(in: try #require(found.first?.match?.snippet)) == ["CAFÉ", "crème"])
        #expect(titles(for: "Café", in: [chat("Cafe society")]) == ["Cafe society"])
    }

    @Test func `writing other than Latin is searched too`() throws {
        let chats = [
            chat("Письмо", ["Привет, мир! Как дела?"]),
            chat("旅行", ["明日は東京へ行きます。"]),
            chat("Αθήνα", ["Πάμε στην Ακρόπολη αύριο."]),
            chat("Boat", ["Paint the hull."])
        ]
        let index = ChatSearchIndex(conversations: chats)

        #expect(titles(for: "привет", in: chats) == ["Письмо"])
        #expect(titles(for: "ακροπολη", in: chats) == ["Αθήνα"])
        let tokyo = index.results(for: "東京")
        #expect(tokyo.map(\.conversationID) == [chats[1].id])
        #expect(emphasised(in: try #require(tokyo.first?.match?.snippet)) == ["東", "京"])
    }

    // MARK: What is searched

    @Test func `a search with no words in it finds nothing`() throws {
        let index = ChatSearchIndex(conversations: [chat("Garden", ["Tomatoes."])])

        #expect(index.results(for: "").isEmpty)
        #expect(index.results(for: "  \n ").isEmpty)
        #expect(index.results(for: "?!…").isEmpty)
    }

    @Test func `only the thread on screen is searched: not versions set aside, other attempts, reasoning or files`() throws {
        let aside = MessageBranch(parentID: nil, messages: [Message(role: .user, text: "A zebra crossing.")])
        let reply = Message(
            role: .assistant,
            text: "Here you are.",
            thinking: "They asked about a zebra.",
            documents: [AttachedDocument(name: "zebra.txt", text: "zebra zebra")],
            otherVersions: [ReplyVersion(text: "The zebra is striped.")]
        )
        let hidden = Conversation(title: "Animals", messages: [Message(role: .user, text: "Which animal?"), reply], branches: [aside])
        let shown = chat("Stripes", ["Tell me about the zebra."])

        #expect(titles(for: "zebra", in: [hidden, shown]) == ["Stripes"])
    }

    @Test func `only the beginning of a very long message is searched`() throws {
        let long = String(repeating: "lorem ipsum dolor ", count: 2000) + "xylophone"
        let early = "A xylophone. " + String(repeating: "lorem ipsum dolor ", count: 6000)
        #expect(long.count > ChatSearchIndex.messageLimit)

        #expect(titles(for: "xylophone", in: [chat("Late", [long]), chat("Early", [early])]) == ["Early"])
    }

    @Test func `a search within a project finds only that project's chats`() throws {
        let garden = Project.ID(UUID())
        let chats = [chat("Tomato beds", project: garden), chat("Tomato red paint", project: Project.ID(UUID())), chat("Tomato soup")]

        #expect(titles(for: "tomato", in: chats, project: garden) == ["Tomato beds"])
        #expect(titles(for: "tomato", in: chats).count == 3)
    }

    @Test func `of two messages that match alike the earlier is the one shown`() throws {
        let twice = chat("Twice", ["Feed the cat.", "Done.", "Feed the cat."])
        let index = ChatSearchIndex(conversations: [twice, chat("Boat", ["Paint the hull."])])

        let match = try #require(index.results(for: "cat").first?.match)

        #expect(match.messageID == twice.messages[0].id)
        #expect(match.role == .user)
    }

    @Test func `no more chats are given than asked for`() {
        let index = ChatSearchIndex(conversations: (1...12).map { chat("Tide table \($0)") })

        #expect(index.results(for: "tide", limit: 5).count == 5)
    }

    @Test func `Chinese and Japanese typed together must be in the chat together`() {
        let trip = chat("旅行", ["明日は東京へ行きます。"])
        let temple = chat("京都", ["京都の東にある寺。"])
        let index = ChatSearchIndex(conversations: [temple, trip])

        #expect(index.results(for: "東京").map(\.conversationID) == [trip.id])
        #expect(index.results(for: "京都").map(\.conversationID) == [temple.id])
        // One character by itself is still a word, and both chats hold this one.
        #expect(index.results(for: "東").count == 2)
        // Half-width kana are the same words as whole-width, and a voicing mark is no word of its own.
        #expect(ChatSearchWords.words(in: "ｶﾀｶﾅ") == ["カ", "タ", "カ", "ナ"])
        #expect(ChatSearchWords.words(in: "\u{309B}\u{3099}").isEmpty)
    }

    @Test func `where the best message lacks the characters typed together, the first that holds them is shown`() throws {
        let both = chat("Notes", ["東は京の反対、東と京、東。京。", "東京へ"])
        let index = ChatSearchIndex(conversations: [both, chat("Boat", ["Paint the hull."])])

        let match = try #require(index.results(for: "東京").first?.match)

        #expect(match.snippet.text.contains("東京"))
    }

    @Test func `message text beyond the room allowed is not read, the most lately active chats first, and titles always are`() {
        let filler = String(repeating: "lorem ipsum dolor ", count: 10)
        let newer = Conversation(title: "Newer", messages: [Message(role: .user, text: filler + "quince")], updatedAt: Self.moment + 60)
        let older = Conversation(title: "Older orchard", messages: [Message(role: .user, text: "A quince tree.")], updatedAt: Self.moment)
        let small = ChatSearchIndex(conversations: [older, newer], textBudget: 100)
        let whole = ChatSearchIndex(conversations: [older, newer])

        #expect(small.results(for: "quince").map(\.conversationID) == [newer.id])
        #expect(small.results(for: "orchard").map(\.conversationID) == [older.id])
        #expect(Set(whole.results(for: "quince").map(\.conversationID)) == [newer.id, older.id])
    }

    // MARK: What was typed as it stands

    @Test func `when no word is found, chats that hold what was typed as it stands are given, most lately active first`() throws {
        let supper = Conversation(title: "Supper", messages: [Message(role: .user, text: "Roast the **tomatoes** 🍅 slowly.")], updatedAt: Self.moment)
        let code = Conversation(title: "C++ notes", messages: [Message(role: .assistant, text: "Use a vector.")], updatedAt: Self.moment + 60)
        let thai = Conversation(title: "Thai", messages: [Message(role: .user, text: "ขอสวัสดีครับ")], updatedAt: Self.moment + 120)
        let stew = Conversation(title: "Tomato stew", messages: [Message(role: .user, text: "With beans.")], updatedAt: Self.moment + 180)
        let index = ChatSearchIndex(conversations: [supper, code, thai, stew])

        // Part of a word: the title that holds it has no line, the message that holds it has, with the part marked.
        let part = index.results(for: " MATO ")
        #expect(part.map(\.conversationID) == [stew.id, supper.id])
        #expect(part.first?.match == nil)
        let found = try #require(part.last?.match)
        #expect(found.messageID == supper.messages[0].id)
        #expect(found.snippet.text == "Roast the tomatoes 🍅 slowly.")
        #expect(emphasised(in: found.snippet) == ["mato"])

        #expect(index.results(for: "🍅").map(\.conversationID) == [supper.id])
        #expect(index.results(for: "++").map(\.conversationID) == [code.id])
        #expect(index.results(for: "สวัสดี").map(\.conversationID) == [thai.id])
        #expect(index.results(for: "zebra").isEmpty)
    }

    @Test func `what was typed a space apart is found a line apart`() throws {
        let supper = Conversation(title: "Supper", messages: [Message(role: .user, text: "Roast the tomatoes\n\n🍅  slowly.")])
        let index = ChatSearchIndex(conversations: [supper])

        let found = try #require(index.results(for: "toes  🍅").first?.match)
        #expect(found.snippet.text == "…the tomatoes 🍅 slowly.")
        #expect(emphasised(in: found.snippet) == ["toes 🍅"])
    }

    @Test func `what was typed as it stands is looked for only in the thread on screen, and in the project asked for`() {
        let garden = Project.ID(UUID())
        let aside = MessageBranch(parentID: nil, messages: [Message(role: .user, text: "Automatic.")])
        let hidden = Conversation(title: "Hidden", messages: [Message(role: .user, text: "Hello.")], branches: [aside])
        let chats = [hidden, chat("Supper", ["Tomatoes."], project: garden), chat("Lunch", ["Tomatoes."])]
        let index = ChatSearchIndex(conversations: chats)

        #expect(index.results(for: "omat", in: ChatSearchScope(projectID: garden)).map(\.conversationID) == [chats[1].id])
        #expect(index.results(for: "omat").count == 2)
    }

    // MARK: The line shown

    /// The parts of a line that stand out.
    private func emphasised(in snippet: ChatSearchSnippet) -> [String] {
        let characters = Array(snippet.text)
        return snippet.emphasis.map { String(characters[$0]) }
    }

    @Test func `a message is shown from its start when the match is near it, with a word at its very start or end marked`() {
        let start = ChatSearchSnippet(of: "Tomatoes need\n\n  sun.", terms: ["tomato"])
        let end = ChatSearchSnippet(of: "They need sun", terms: ["sun"])

        #expect(start.text == "Tomatoes need sun.")
        #expect(start.emphasis == [0..<8])
        #expect(end.text == "They need sun")
        #expect(end.emphasis == [10..<13])
    }

    @Test func `even a short message is shown from just before the match, without Markdown's marks`() {
        let reply = "**Whispers of the Brew** Warm tea is a soothing habit for the evening."
        let snippet = ChatSearchSnippet(of: reply, terms: ["soothing", "habit"])
        let listed = ChatSearchSnippet(of: "## Plan\n- **Water** the `tomato_bed` [daily](https://x.example/a) | ok", terms: ["daily"])

        #expect(snippet.text == "…tea is a soothing habit for the evening.")
        #expect(emphasised(in: snippet) == ["soothing", "habit"])
        #expect(listed.text == "…tomato_bed daily ok")
        #expect(emphasised(in: listed) == ["daily"])
    }

    @Test(arguments: ["\n", "\n ", "![", "[x](", "[](", "[", "-", "_", "# "])
    func `a long run of one mark is stripped without the time growing with its square`(mark: String) {
        let text = String(repeating: mark, count: 200_000) + " word"

        // The processor's time, not the clock's: a busy machine does not make it longer.
        let taken = ProcessorTime.seconds { _ = MarkdownPlainText.plain(text) }

        #expect(taken < 5)
    }

    @Test func `Markdown's marks are taken out and the words kept`() {
        let markdown = "# Title\n\n- one *two* __three__ ~~four~~\n> `snake_case` [link](https://x.example)\n\n| a | b |\n|---|:-:|\n```swift\nlet x = 1\n```"

        #expect(MarkdownPlainText.plain(markdown).collapsingWhitespace == "Title one two three four snake_case link a b let x = 1")
    }

    @Test func `a long message is shown from just before the first matching word, between whole words`() {
        let filler = String(repeating: "lorem ipsum dolor sit amet ", count: 20)
        let snippet = ChatSearchSnippet(of: filler + "the quince tree and another quince " + filler, terms: ["quince"])

        #expect(snippet.text.hasPrefix("…amet the quince tree and another quince lorem ipsum"))
        #expect(snippet.text.hasSuffix(" ipsum…") || snippet.text.hasSuffix(" dolor…") || snippet.text.hasSuffix(" sit…")
            || snippet.text.hasSuffix(" amet…") || snippet.text.hasSuffix(" lorem…"))
        #expect(snippet.text.count <= ChatSearchSnippet.length + 2)
        #expect(emphasised(in: snippet) == ["quince", "quince"])
    }

    @Test func `a match at the very end or the very start of a long message is shown`() {
        let filler = String(repeating: "lorem ipsum dolor sit amet ", count: 20)
        let end = ChatSearchSnippet(of: filler + "quince", terms: ["quince"])
        let start = ChatSearchSnippet(of: "Quince " + filler, terms: ["quince"])

        #expect(end.text == "…sit amet quince")
        #expect(emphasised(in: end) == ["quince"])
        #expect(start.text.hasPrefix("Quince lorem") && start.text.hasSuffix(ChatSearchSnippet.ellipsis))
        #expect(start.emphasis == [0..<6])
    }

    @Test func `a word longer than the line is cut rather than left out, and a message without the words shows its beginning`() {
        let endless = String(repeating: "a", count: 300)
        let cut = ChatSearchSnippet(of: "See \(endless) there", terms: ["aaa"])
        let plain = ChatSearchSnippet(of: String(repeating: "lorem ipsum ", count: 30), terms: ["quince"])

        #expect(cut.text == "See " + String(repeating: "a", count: ChatSearchSnippet.length - 4) + ChatSearchSnippet.ellipsis)
        #expect(cut.emphasis == [4..<ChatSearchSnippet.length])
        #expect(plain.text.hasPrefix("lorem ipsum") && plain.text.hasSuffix("…") && plain.emphasis.isEmpty)
    }

    @Test func `the marks stay on the words where comparing changes how long a word is, or the message begins with nothing to see`() {
        let terms = ChatSearchWords.terms(of: "straße İSTANBUL", limit: 8)
        let folded = ChatSearchSnippet(of: "Die Straße nach İstanbul", terms: terms)
        let unseen = ChatSearchSnippet(of: "\u{200B}Tomatoes need sun ", terms: ["tomato"])

        #expect(emphasised(in: folded) == ["Straße", "İstanbul"])
        #expect(emphasised(in: ChatSearchSnippet(of: "Die Straße nach İstanbul", containing: "nach i")) == ["nach İ"])
        #expect(unseen.text == "\u{200B}Tomatoes need sun")
        #expect(emphasised(in: unseen) == ["Tomatoes"])
    }
}
