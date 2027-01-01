import Foundation
import HearthDomain
@testable import HearthUI
import os
import Testing

/// The personas page of the settings, and giving a new chat a persona.
@MainActor
struct PersonaTests {
    /// The chat presenter on a new chat, over a server that offers two models and keeps what it was asked.
    @MainActor
    final class Fixture {
        nonisolated static let plain = ChatModel(id: ChatModel.ID("gemma4:latest"))
        nonisolated static let thinker = ChatModel(id: ChatModel.ID("qwen3:latest"), canThink: true)
        static let reviewer = Persona(name: "Code reviewer", instructions: "Review code for bugs first.", modelID: thinker.id, thinkingLevel: .high)
        static let planner = Persona(name: "Travel planner", instructions: "Plan trips day by day.", modelID: ChatModel.ID("gone:latest"), thinkingLevel: .low)

        /// The system message of each request the server was sent.
        let asked = OSAllocatedUnfairLock(initialState: [String]())
        let conversationStore = PresenterFixtures.conversationStore()
        let personaStore = PresenterFixtures.personaStore([Fixture.reviewer, Fixture.planner])
        let settingsStore = PresenterFixtures.settingsStore(ServerSettings(ollamaAddress: "https://ollama.example", isFollowUpsEnabled: false))

        func makeTestSubject() async throws -> ChatPresenter {
            let asked = asked
            let chat = ChatDataProvider(
                fetchModels: { _ in [] },
                streamChat: { _, request in
                    asked.withLock { $0.append(request.messages.first?.text ?? "") }
                    return AsyncThrowingStream { continuation in
                        continuation.yield(.text("An answer."))
                        continuation.finish()
                    }
                },
                complete: { _, _ in "" }
            )
            var dependencies = PresenterFixtures.chatDependencies()
            dependencies.chat = ChatInteractor(chat: chat, search: SearchDataProvider { _, _ in [] })
            dependencies.notifications = NotificationsFixture(permission: .denied).provider
            dependencies.settingsStore = settingsStore
            dependencies.modelStore = ModelStore(fetchModels: { _ in [Fixture.plain, Fixture.thinker] })
            dependencies.conversationStore = conversationStore
            dependencies.personaStore = personaStore
            let subject = ChatPresenter(dependencies: dependencies)
            await subject.loadAction()
            subject.viewModel.selectedModel = Self.plain
            return subject
        }
    }

    // MARK: Settings

    @Test func `a persona written on the page is added with the model and effort it prefers, and the fields are emptied`() async {
        let fixture = SettingsPresenterTests.Fixture()
        let subject = fixture.makeTestSubject()
        #expect(subject.personasStatus == Strings.personasNone)
        #expect(!subject.canSavePersona)

        subject.viewModel.personaNameDraft = "Code reviewer "
        subject.viewModel.personaInstructionsDraft = "Review code for bugs first."
        subject.viewModel.personaModelDraft = ChatModel.ID("llama3.2:latest")
        subject.viewModel.personaLevelDraft = .high
        #expect(subject.canSavePersona)
        await subject.savePersonaAction()

        let kept = fixture.personaStore.personas.first
        #expect((kept?.name, kept?.modelID, kept?.thinkingLevel) == ("Code reviewer", ChatModel.ID("llama3.2:latest"), .high))
        #expect(subject.viewModel.personaNameDraft.isEmpty && subject.viewModel.personaInstructionsDraft.isEmpty)
        #expect(subject.viewModel.personaModelDraft == nil && subject.viewModel.personaLevelDraft == nil)
        #expect(subject.viewModel.personaEdit.error == nil)
        #expect(subject.personasStatus == Strings.personasSaved(number: 1))
    }

    @Test func `a tapped persona is changed in place, its preferences among the fields, and Cancel leaves it as it was`() async throws {
        let fixture = SettingsPresenterTests.Fixture()
        let subject = fixture.makeTestSubject()
        let draft = PersonaDraft(name: "Planner", instructions: "Plan trips.", modelID: ChatModel.ID("gone:latest"), thinkingLevel: .low)
        let persona = try await fixture.personaStore.save(draft)

        subject.editPersonaAction(persona.id)
        #expect((subject.viewModel.personaModelDraft, subject.viewModel.personaLevelDraft) == (ChatModel.ID("gone:latest"), .low))
        // A preferred model the server no longer lists is still among the choices, so that saving does not drop it.
        #expect(subject.personaModelChoices.first?.id == ChatModel.ID("gone:latest"))
        subject.viewModel.personaInstructionsDraft = "Never kept"
        subject.cancelPersonaEditAction()
        #expect(fixture.personaStore.personas.first?.instructions == "Plan trips.")

        subject.editPersonaAction(persona.id)
        subject.viewModel.personaInstructionsDraft = "Plan trips day by day."
        subject.viewModel.personaModelDraft = nil
        subject.viewModel.personaLevelDraft = nil
        await subject.savePersonaAction()

        #expect(fixture.personaStore.personas.map(\.id) == [persona.id])
        #expect(fixture.personaStore.personas.first == Persona(
            id: persona.id, name: "Planner", instructions: "Plan trips day by day.", updatedAt: fixture.personaStore.personas[0].updatedAt
        ))
        #expect(subject.viewModel.personaEdit.editingID == nil)
    }

    @Test func `a name already taken is said, and deleting the persona being changed empties the fields`() async throws {
        let fixture = SettingsPresenterTests.Fixture()
        let subject = fixture.makeTestSubject()
        let persona = try await fixture.personaStore.save(PersonaDraft(name: "Planner", instructions: "Plan trips."))

        subject.viewModel.personaNameDraft = "planner"
        subject.viewModel.personaInstructionsDraft = "Another way."
        await subject.savePersonaAction()
        #expect(subject.viewModel.personaEdit.error == Strings.personaNameTaken)
        #expect(subject.viewModel.personaInstructionsDraft == "Another way.")

        subject.editPersonaAction(persona.id)
        await subject.deletePersonaAction(persona.id)

        #expect(fixture.personaStore.personas.isEmpty)
        #expect(subject.viewModel.personaEdit.editingID == nil && subject.viewModel.personaNameDraft.isEmpty)
    }

    @Test func `erasing everything takes the personas too`() async throws {
        let fixture = SettingsPresenterTests.Fixture()
        let subject = fixture.makeTestSubject()
        try await fixture.personaStore.save(PersonaDraft(name: "Planner", instructions: "Plan trips."))

        await subject.eraseAction()

        #expect(fixture.personaStore.personas.isEmpty)
    }

    // MARK: Chat

    @Test func `choosing a persona in a new chat gives it the copy, the model and the effort`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()
        #expect(subject.offersPersonas)

        subject.choosePersonaAction(Fixture.reviewer.id)

        #expect(subject.chatPersona == ChatPersona(name: "Code reviewer", instructions: "Review code for bugs first."))
        #expect(subject.isChosen(Fixture.reviewer) && !subject.isChosen(Fixture.planner))
        #expect(subject.viewModel.selectedModel == Fixture.thinker)
        #expect(subject.thinkingLevel == .high && subject.turnSettings.thinkingLevel == .high)
    }

    @Test func `a persona's model and effort are for its chat alone: what is saved for other chats is unchanged`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()
        let saved = subject.settings

        subject.choosePersonaAction(Fixture.reviewer.id)
        #expect(subject.settings == saved)
        #expect(subject.settings.defaultModelID != Fixture.thinker.id && subject.settings.thinkingLevel == .medium)

        await subject.newChatAction()
        #expect(subject.thinkingLevel == .medium)
    }

    @Test func `a preferred model the server does not offer leaves the model as it was, and the effort with it when it cannot think`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()

        subject.choosePersonaAction(Fixture.planner.id)

        #expect(subject.chatPersona?.name == "Travel planner")
        #expect(subject.viewModel.selectedModel == Fixture.plain)
        #expect(subject.thinkingLevel == .medium)
    }

    @Test func `before the first message the persona can be changed and removed`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()

        subject.choosePersonaAction(Fixture.reviewer.id)
        subject.choosePersonaAction(Fixture.planner.id)
        #expect(subject.chatPersona?.name == "Travel planner")

        subject.choosePersonaAction(nil)
        #expect(subject.chatPersona == nil)
    }

    @Test func `the chat sends its persona, keeps it once saved, and cannot change it after the first message`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()
        subject.choosePersonaAction(Fixture.planner.id)
        subject.viewModel.draft = "Three days in Hobart?"

        await subject.sendAction()
        subject.choosePersonaAction(Fixture.reviewer.id)
        subject.choosePersonaAction(nil)
        // Changing or deleting the persona afterwards leaves the chat's copy as it was.
        try await fixture.personaStore.delete(Fixture.planner.id)
        await subject.regenerateAction()

        let block = "For this conversation, take on this role the user has set up, named \"Travel planner\":\nPlan trips day by day."
        let asked = fixture.asked.withLock { $0 }
        #expect(asked.count == 2 && asked.allSatisfy { $0.contains(block) })
        #expect(!subject.canChoosePersona && !subject.offersPersonas)
        #expect(subject.chatPersona == Fixture.planner.snapshot)
        #expect(fixture.conversationStore.conversation(for: subject.viewModel.conversation.id)?.persona == Fixture.planner.snapshot)
    }

    @Test func `a new chat begins without the last chat's persona`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()
        subject.choosePersonaAction(Fixture.reviewer.id)

        await subject.newChatAction()

        #expect(subject.chatPersona == nil)
    }
}
