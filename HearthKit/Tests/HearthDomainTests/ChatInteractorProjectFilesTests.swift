import Foundation
@testable import HearthDomain
import Testing

/// What a turn of a chat is given of its project's reference files: all of them while they fit, the passages nearest
/// in meaning when they do not and those can be told, and the passages that match the question's words otherwise.
struct ChatInteractorProjectFilesTests {
    private static let filler = String(repeating: "The garden log has nothing to say today.\n", count: 2000)
    private static let log = AttachedDocument(name: "log.txt", text: filler + "Slugs ate the lettuce in the north bed.\n" + filler)
    private static let beds = AttachedDocument(name: "beds.txt", text: "Four raised beds.")
    private static let passages = [
        DocumentPassage(documentID: log.id, name: "log.txt", ordinal: 67, page: nil, text: "Slugs ate the lettuce in the north bed."),
        DocumentPassage(documentID: log.id, name: "log.txt", ordinal: 2, page: nil, text: "The garden log has nothing to say today.")
    ]
    private static let web = SearchSource(title: "Slugs", url: URL(filePath: "/slugs"), snippet: "They eat lettuce.")

    /// How a turn's files were asked for.
    private struct Asked: Sendable {
        var questions: [String] = []
        var textsCount = 0
    }

    private func files(_ texts: [AttachedDocument], nearest: [DocumentPassage]?, asked: Box<Asked> = Box(Asked())) -> ProjectFilesProvider {
        ProjectFilesProvider(
            texts: { _ in
                asked.update { $0.textsCount += 1 }
                return texts
            },
            nearestPassages: { _, question in
                asked.update { $0.questions.append(question) }
                return nearest
            }
        )
    }

    private func turn(in project: Project, searchMode: SearchModeKind = .off, style: ReplyStyle = .chat, canRemember: Bool = false) -> ChatInteractor.Turn {
        ChatInteractor.Turn(
            history: [
                Message(role: .user, text: "Tell me about the garden."),
                Message(role: .assistant, text: "It has beds."),
                Message(role: .user, text: "What happened to the lettuce?")
            ],
            model: InteractorHarness.model,
            settings: InteractorHarness.settings,
            searchMode: searchMode,
            style: style,
            remember: canRemember ? { _ in .refused(.notStored) } : nil,
            project: project
        )
    }

    private func system(of fixture: InteractorHarness.Fixture) throws -> String {
        try #require(fixture.requests.values.first?.messages.first?.text)
    }

    /// The system message with the turn's own made-up fence marker replaced, so that two turns can be compared.
    private func comparable(_ system: String) throws -> String {
        let marker = try #require(system.firstMatch(of: /FILE-[A-Za-z0-9-]+/)?.output)
        return system.replacingOccurrences(of: marker, with: "FENCE")
    }

    // MARK: Within the allowance

    @Test func `files that fit are given whole, and their meaning is never asked after`() async throws {
        let asked = Box(Asked())
        let fixture = InteractorHarness.makeTestSubject(files: files([Self.beds], nearest: Self.passages, asked: asked))

        let events = try await InteractorHarness.events(fixture.subject.run(turn(in: .holding([Self.beds]))))

        #expect(try system(of: fixture).contains("Reference file \"beds.txt\":"))
        #expect(try system(of: fixture).contains("Four raised beds."))
        #expect(try !system(of: fixture).contains("[1] Reference file"))
        #expect(asked.value.questions.isEmpty)
        #expect(!events.contains { if case .documentSources = $0 { true } else { false } })
    }

    // MARK: Over it, by meaning

    @Test func `files too long are given as the passages found by meaning, numbered, and the texts are not read`() async throws {
        let asked = Box(Asked())
        let fixture = InteractorHarness.makeTestSubject(files: files([Self.log], nearest: Self.passages, asked: asked))

        _ = try await InteractorHarness.events(fixture.subject.run(turn(in: .holding([Self.log]))))

        let system = try system(of: fixture)
        #expect(system.contains("[1] Reference file \"log.txt\", passage 67:"))
        #expect(system.contains("[2] Reference file \"log.txt\", passage 2:"))
        #expect(system.contains("Mark what you take from a passage with its number, as [1], [2]."))
        #expect(!system.contains("Passages of reference file"))
        // The follow-up is asked together with the message it follows, as the search by words is.
        #expect(asked.value.questions == ["Tell me about the garden.\nWhat happened to the lettuce?"])
        #expect(asked.value.textsCount == 0)
    }

    @Test func `the passages a reply cites are reported once it is written, and those it does not cite are dropped`() async throws {
        let fixture = InteractorHarness.makeTestSubject(rounds: [[.text("Slugs ate it "), .text("[1].")]], files: files([Self.log], nearest: Self.passages))

        let events = try await InteractorHarness.events(fixture.subject.run(turn(in: .holding([Self.log]))))

        let cited = events.compactMap { if case .documentSources(let sources) = $0 { sources } else { nil } }
        #expect(cited == [[DocumentSource(number: 1, passage: Self.passages[0])]])
    }

    @Test func `a reply that cites none reports none, and a spoken one is not asked to cite`() async throws {
        let silent = InteractorHarness.makeTestSubject(rounds: [[.text("Slugs ate it.")]], files: files([Self.log], nearest: Self.passages))
        let spoken = InteractorHarness.makeTestSubject(rounds: [[.text("Slugs ate it [1].")]], files: files([Self.log], nearest: Self.passages))

        let first = try await InteractorHarness.events(silent.subject.run(turn(in: .holding([Self.log]))))
        let second = try await InteractorHarness.events(spoken.subject.run(turn(in: .holding([Self.log]), style: .voice)))

        #expect(first.contains { $0 == .documentSources([]) })
        #expect(!second.contains { if case .documentSources = $0 { true } else { false } })
        #expect(try system(of: spoken).contains("[1] Reference file \"log.txt\", passage 67:"))
        #expect(try !system(of: spoken).contains("Mark what you take"))
    }

    @Test func `passages are numbered on from the web results found before the reply, and only passages become file sources`() async throws {
        let fixture = InteractorHarness.makeTestSubject(
            rounds: [[.text("The web says slugs [1], and so does the log [2].")]],
            files: files([Self.log], nearest: Self.passages),
            search: { _ in [Self.web] }
        )

        let events = try await InteractorHarness.events(fixture.subject.run(turn(in: .holding([Self.log]), searchMode: .always)))

        let system = try system(of: fixture)
        #expect(system.contains("[2] Reference file \"log.txt\", passage 67:"))
        #expect(system.contains("[3] Reference file \"log.txt\", passage 2:"))
        #expect(events.contains { $0 == .sources([Self.web]) })
        #expect(events.contains { $0 == .documentSources([DocumentSource(number: 2, passage: Self.passages[0])]) })
    }

    @Test func `web results the model asks for itself are numbered on from the passages`() async throws {
        let fixture = InteractorHarness.makeTestSubject(
            rounds: [[.searchRequested(SearchRequest(query: "slugs"))], [.text("The log [1], the web [3].")]],
            files: files([Self.log], nearest: Self.passages),
            search: { _ in [Self.web] }
        )

        let events = try await InteractorHarness.events(fixture.subject.run(turn(in: .holding([Self.log]), searchMode: .automatic)))

        let results = try #require(fixture.requests.values.last?.messages.last?.text)
        #expect(results.contains("[3] file:///slugs"))
        #expect(!results.contains("[1] file:///slugs"))
        #expect(events.contains { $0 == .documentSources([DocumentSource(number: 1, passage: Self.passages[0])]) })
    }

    // MARK: Over it, by words

    @Test func `when the meaning cannot be told the turn is exactly the one searching by words always gave`() async throws {
        let project = Project.holding([Self.log, Self.beds])
        let byWords = InteractorHarness.makeTestSubject(files: files([Self.log, Self.beds], nearest: nil))
        let emptyFound = InteractorHarness.makeTestSubject(files: files([Self.log, Self.beds], nearest: []))

        let events = try await InteractorHarness.events(byWords.subject.run(turn(in: project)))
        _ = try await InteractorHarness.events(emptyFound.subject.run(turn(in: project)))

        // What the builder writes when it is handed the whole texts, as it was before passages were found by meaning.
        let builder = PromptBuilder(instructions: "", project: project, projectFiles: .texts([Self.log, Self.beds]), projectFence: "FENCE")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let expected = try #require(builder.messages(history: turn(in: project).history, sources: [], style: .chat, now: now).first?.text)
        let system = try comparable(system(of: byWords))
        #expect(system == expected)
        #expect(try comparable(self.system(of: emptyFound)) == expected)
        #expect(system.contains("Passages of reference file \"log.txt\":"))
        #expect(system.contains("Slugs ate the lettuce in the north bed."))
        #expect(system.contains("Nothing was quoted from: \"beds.txt\"."))
        #expect(!events.contains { if case .documentSources = $0 { true } else { false } })
    }

    @Test func `a project whose files cannot be read is told only its name`() async throws {
        let fixture = InteractorHarness.makeTestSubject(files: files([], nearest: nil))

        _ = try await InteractorHarness.events(fixture.subject.run(turn(in: .holding([Self.log]))))

        #expect(try system(of: fixture).contains("part of the user's project \"Garden\"."))
        #expect(try !system(of: fixture).contains("Reference file"))
    }

    // MARK: Memory

    @Test func `memory stays closed in a project with files, whichever way they are given`() async throws {
        let byMeaning = InteractorHarness.makeTestSubject(files: files([Self.log], nearest: Self.passages))
        let byWords = InteractorHarness.makeTestSubject(files: files([Self.log], nearest: nil))
        let none = InteractorHarness.makeTestSubject()

        _ = try await InteractorHarness.events(byMeaning.subject.run(turn(in: .holding([Self.log]), canRemember: true)))
        _ = try await InteractorHarness.events(byWords.subject.run(turn(in: .holding([Self.log]), canRemember: true)))
        _ = try await InteractorHarness.events(none.subject.run(turn(in: Project(name: "Garden"), canRemember: true)))

        #expect(byMeaning.requests.values.map(\.isMemoryOffered) == [false])
        #expect(byWords.requests.values.map(\.isMemoryOffered) == [false])
        #expect(none.requests.values.map(\.isMemoryOffered) == [true])
    }
}
