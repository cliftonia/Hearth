import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// What may be kept as a persona, how the list reaches the disk, and what happens when it cannot.
@MainActor
struct PersonaStoreTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let reviewer = Persona(name: "Code reviewer", instructions: "Review code for bugs first.")

    private func makeTestSubject(holding stored: [Persona] = [], saved: Recorder<[Persona]> = Recorder()) async throws -> PersonaStore {
        let subject = PersonaStore(provider: PersonaDataProvider(load: { stored }, save: { saved.record($0) }), clock: { Self.now })
        try await subject.load()
        return subject
    }

    @Test func `a persona is kept trimmed, with its name on one line and what it prefers, at the top of the list and on disk`() async throws {
        let saved = Recorder<[Persona]>()
        let subject = try await makeTestSubject(holding: [Self.reviewer], saved: saved)
        let model = ChatModel.ID("qwen3:latest")
        let draft = PersonaDraft(name: " Travel\nplanner ", instructions: "\nPlan trips day by day.\n", modelID: model, thinkingLevel: .high)

        let kept = try await subject.save(draft)

        #expect((kept.name, kept.instructions) == ("Travel planner", "Plan trips day by day."))
        #expect((kept.modelID, kept.thinkingLevel, kept.updatedAt) == (model, .high, Self.now))
        #expect(subject.personas.map(\.name) == ["Travel planner", "Code reviewer"])
        #expect(saved.values.last == subject.personas)
    }

    @Test func `a persona outside the limits, or with another's name in any case, is refused and nothing is written`() async throws {
        let saved = Recorder<[Persona]>()
        let subject = try await makeTestSubject(holding: [Self.reviewer], saved: saved)
        let longName = String(repeating: "n", count: PersonaRules.maximumNameLength + 1)
        let longText = String(repeating: "t", count: PersonaRules.maximumInstructionsLength + 1)

        await #expect(throws: PersonaRefusalKind.emptyName) { try await subject.save(PersonaDraft(name: " \n", instructions: "Text")) }
        await #expect(throws: PersonaRefusalKind.nameTooLong) { try await subject.save(PersonaDraft(name: longName, instructions: "Text")) }
        await #expect(throws: PersonaRefusalKind.emptyInstructions) { try await subject.save(PersonaDraft(name: "Name", instructions: "  ")) }
        await #expect(throws: PersonaRefusalKind.instructionsTooLong) { try await subject.save(PersonaDraft(name: "Name", instructions: longText)) }
        await #expect(throws: PersonaRefusalKind.duplicateName) { try await subject.save(PersonaDraft(name: "code REVIEWER", instructions: "Text")) }

        #expect(subject.personas == [Self.reviewer])
        #expect(saved.values.isEmpty)
    }

    @Test func `a full list takes no new persona but still lets one be changed, under its own name too`() async throws {
        let full = (0..<PersonaRules.maximumCount).map { Persona(name: "Persona \($0)", instructions: "Text") }
        let subject = try await makeTestSubject(holding: full)

        await #expect(throws: PersonaRefusalKind.full) { try await subject.save(PersonaDraft(name: "One more", instructions: "Text")) }
        try await subject.save(PersonaDraft(name: "PERSONA 3", instructions: "Changed"), as: full[3].id)

        #expect(subject.personas.count == PersonaRules.maximumCount)
        #expect((subject.personas.first?.id, subject.personas.first?.instructions) == (full[3].id, "Changed"))
    }

    @Test func `a change that cannot be written is undone`() async throws {
        let subject = PersonaStore(provider: PersonaDataProvider(load: { [Self.reviewer] }, save: { _ in throw URLError(.cannotWriteToFile) }))
        try await subject.load()

        await #expect(throws: PersonaRefusalKind.notStored) { try await subject.save(PersonaDraft(name: "Travel planner", instructions: "Plan.")) }
        await #expect(throws: URLError.self) { try await subject.delete(Self.reviewer.id) }
        await #expect(throws: URLError.self) { try await subject.eraseAll() }

        #expect(subject.personas == [Self.reviewer])
    }

    @Test func `deleting and erasing leave nothing in the list or on disk`() async throws {
        let saved = Recorder<[Persona]>()
        let planner = Persona(name: "Travel planner", instructions: "Plan trips.")
        let subject = try await makeTestSubject(holding: [Self.reviewer, planner], saved: saved)

        try await subject.delete(planner.id)
        #expect(saved.values.last == [Self.reviewer])

        try await subject.eraseAll()
        #expect(subject.personas.isEmpty)
        #expect(saved.values.last == [])
    }
}

/// The copy of a persona a chat keeps: on disk, on the wire, and in what the model is told.
struct ChatPersonaTests {
    /// A wire example of the shared `Spec` folder, as far as this needs it.
    private struct WireFile: Decodable {
        let id: String
        let put: JSONValue
    }

    private static let persona = ChatPersona(name: "Travel planner", instructions: "Plan trips day by day.")

    @Test func `a chat keeps its persona on disk, through every copy, and one saved before personas reads as having none`() throws {
        let chat = Conversation(title: "Hobart", messages: [Message(role: .user, text: "Three days?")]).withPersona(Self.persona)
        let plain = Conversation(title: "Plain")

        let read = try JSONDecoder().decode(Conversation.self, from: JSONEncoder().encode(chat))
        let old = try JSONDecoder().decode(Conversation.self, from: JSONEncoder().encode(plain))

        #expect(read.persona == Self.persona)
        #expect(chat.updating(title: "Tasmania").modified(at: Date()).replacing(chat.messages[0]).persona == Self.persona)
        #expect(chat.withPersona(nil).persona == nil)
        #expect(old.persona == nil)
        #expect(String(bytes: try JSONEncoder().encode(plain), encoding: .utf8)?.contains("persona") == false)
    }

    @Test func `the persona goes to the wire as persona and back, and a chat without one writes none`() throws {
        let chat = Conversation(title: "Hobart").withPersona(Self.persona)

        let json = try chat.syncBody().objectValue ?? [:]
        let back = try Conversation(from: try SyncWire.decode(ConversationBodyDTO.self, from: .object(json)), id: chat.id, modifiedAt: Date())
        let plain = try Conversation(title: "Plain").syncBody().objectValue ?? [:]
        let plainBack = try Conversation(from: try SyncWire.decode(ConversationBodyDTO.self, from: .object(plain)), id: chat.id, modifiedAt: Date())

        #expect(json["persona"]?.objectValue == ["name": .string("Travel planner"), "instructions": .string("Plan trips day by day.")])
        #expect(back.persona == Self.persona)
        #expect(plain["persona"] == nil)
        #expect(plainBack.persona == nil)
        #expect(SyncWire.conversationFields.contains("persona"))
    }

    @Test func `the mark of an imported chat is kept on disk, through every copy and on the wire, and is written only where it is set`() throws {
        let chat = Conversation(title: "Hobart", messages: [Message(role: .user, text: "Three days?")], isImported: true)
        let plain = Conversation(title: "Plain")

        let read = try JSONDecoder().decode(Conversation.self, from: JSONEncoder().encode(chat))
        let json = try chat.syncBody().objectValue ?? [:]
        let back = try Conversation(from: try SyncWire.decode(ConversationBodyDTO.self, from: .object(json)), id: chat.id, modifiedAt: Date())

        #expect(read.isImported && back.isImported && json["isImported"] == .bool(true))
        #expect(chat.updating(title: "Tasmania").modified(at: Date()).replacing(chat.messages[0]).withPersona(Self.persona).isImported)
        #expect(String(bytes: try JSONEncoder().encode(plain), encoding: .utf8)?.contains("isImported") == false)
        #expect(try plain.syncBody().objectValue?["isImported"] == nil)
        #expect(try !JSONDecoder().decode(Conversation.self, from: JSONEncoder().encode(plain)).isImported)
    }

    @Test func `the wire example's persona is read into the conversation`() throws {
        let file = try Spec.load(WireFile.self, "wire/conversation.json")
        let id = Conversation.ID(try #require(UUID(uuidString: file.id)))

        let body = try #require(file.put.objectValue?["body"])

        let conversation = try Conversation(from: try SyncWire.decode(ConversationBodyDTO.self, from: body), id: id, modifiedAt: Date())

        #expect(conversation.persona == ChatPersona(name: "Travel planner", instructions: "Plan trips day by day, with times and costs."))
        #expect(conversation.isImported)
        #expect(conversation.branches.first?.parentID == conversation.messages.last?.id && conversation.branches.first?.messages.count == 1)
        #expect(conversation.messages.first?.contextSummary == "Goal\nA morning swim at Mooloolaba.")
    }

    @Test func `a turn tells the model its persona after the user's instructions and before what is remembered`() async throws {
        let fixture = InteractorHarness.makeTestSubject()
        let settings = ServerSettings(ollamaAddress: "https://ollama.example", customInstructions: "Use metric units.")
        let memory = Memory(id: Memory.ID("m1"), text: "Lives in Brisbane", isFromUser: true, createdAt: Date(), updatedAt: Date())
        let history = [Message(role: .user, text: "Three days in Hobart?")]
        let turn = ChatInteractor.Turn(
            history: history, model: InteractorHarness.model, settings: settings, searchMode: .off, style: .voice, memories: [memory], persona: Self.persona
        )
        let plain = ChatInteractor.Turn(
            history: history, model: InteractorHarness.model, settings: settings, searchMode: .off, style: .voice, memories: [memory]
        )

        _ = try await InteractorHarness.events(fixture.subject.run(turn))
        _ = try await InteractorHarness.events(fixture.subject.run(plain))

        let block = "For this conversation, take on this role the user has set up, named \"Travel planner\":\nPlan trips day by day."
        let system = try #require(fixture.requests.values.first?.messages.first?.text)
        let instructions = try #require(system.range(of: "Use metric units."))
        let role = try #require(system.range(of: block))
        let remembered = try #require(system.range(of: "[m1] Lives in Brisbane"))
        #expect(instructions.upperBound < role.lowerBound && role.upperBound < remembered.lowerBound)
        // Without a persona the message is the same with that one paragraph gone.
        #expect(fixture.requests.values.last?.messages.first?.text == system.replacingOccurrences(of: block + "\n\n", with: ""))
    }
}
