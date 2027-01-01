import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// Search by meaning in the settings: when its switch can be thrown, the model it takes, what its row says, and
/// that switching it off deletes what was read.
@MainActor
struct SettingsMeaningSearchTests {
    typealias Fixture = SettingsPresenterTests.Fixture

    /// The settings with the given embedding models on the chat server, loaded and asked for them.
    private func makeTestSubject(_ fixture: Fixture, models: [String]) async -> SettingsPresenter {
        fixture.embeddingModels = models
        let subject = fixture.makeTestSubject()
        await subject.loadAction()
        await subject.loadEmbeddingModelsAction()
        return subject
    }

    @Test func `it is off to begin with, and cannot be switched on while the server lists no embedding model`() async {
        let subject = await makeTestSubject(Fixture(), models: [])

        #expect(!subject.viewModel.isMeaningSearchEnabled)
        #expect(subject.meaningSearchStatus == "Off")
        #expect(!subject.canSwitchMeaningSearch)
        #expect(subject.embeddingModels.isEmpty)
        #expect(subject.embeddingModelsNote == "Add an embedding model to your chat server to search by meaning.")
    }

    @Test func `switched on, it takes the first of the server's embedding models and is kept at once`() async {
        let fixture = Fixture()
        let subject = await makeTestSubject(fixture, models: ["embedder-a", "embedder-b"])
        #expect(subject.canSwitchMeaningSearch)

        subject.viewModel.isMeaningSearchEnabled = true
        await subject.meaningSearchChangedAction()

        #expect(fixture.settingsStore.settings.isMeaningSearchEnabled)
        #expect(fixture.settingsStore.settings.embeddingModel == "embedder-a")

        subject.viewModel.embeddingModel = "embedder-b"
        await subject.meaningSearchChangedAction()
        #expect(fixture.settingsStore.settings.embeddingModel == "embedder-b")
    }

    @Test func `its row says how much has been read, and the numbers are written as the reader's country writes them`() async {
        let settings = ServerSettings(ollamaAddress: "https://a.example", isMeaningSearchEnabled: true, embeddingModel: "embedder-a")
        let fixture = Fixture(settings: settings)
        let subject = await makeTestSubject(fixture, models: ["embedder-a"])
        #expect(subject.meaningSearchStatus == "On · No messages read yet")

        fixture.meaningSearch.refresh()
        for _ in 0..<10_000 where fixture.meaningSearch.progress == nil {
            await Task.yield()
        }

        #expect(subject.meaningSearchStatus == "On · 0 of 0 messages read")
        #expect(Strings.meaningIndexProgress(number: 1_240, total: 3_010) == "1,240 of 3,010 messages read")
    }

    @Test func `a model the server no longer lists is still shown as the one chosen, and it can still be switched off`() async {
        let settings = ServerSettings(ollamaAddress: "https://a.example", isMeaningSearchEnabled: true, embeddingModel: "embedder-gone")
        let fixture = Fixture(settings: settings)
        let subject = await makeTestSubject(fixture, models: [])

        #expect(subject.embeddingModels == ["embedder-gone"])
        #expect(subject.canSwitchMeaningSearch)
    }

    @Test func `switching it off is kept and deletes the index`() async {
        let settings = ServerSettings(ollamaAddress: "https://a.example", isMeaningSearchEnabled: true, embeddingModel: "embedder-a")
        let fixture = Fixture(settings: settings)
        let subject = await makeTestSubject(fixture, models: ["embedder-a"])

        subject.viewModel.isMeaningSearchEnabled = false
        await subject.meaningSearchChangedAction()

        #expect(!fixture.settingsStore.settings.isMeaningSearchEnabled)
        #expect(fixture.meaningFile.all.count == 1)
        #expect(fixture.meaningFile.all.first == .some(nil))
        #expect(subject.meaningSearchStatus == "Off")
    }

    @Test func `the choice of model shows only once it is switched on, when a model is chosen`() async {
        let subject = await makeTestSubject(Fixture(), models: ["embedder-a", "embedder-b"])
        #expect(!subject.showsEmbeddingModelPicker)

        subject.viewModel.isMeaningSearchEnabled = true
        await subject.meaningSearchChangedAction()

        #expect(subject.showsEmbeddingModelPicker)
        #expect(subject.embeddingModels.contains(subject.viewModel.embeddingModel))
    }

    @Test func `another chat server's address deletes what the last one's model read`() async {
        let settings = ServerSettings(ollamaAddress: "https://a.example", isMeaningSearchEnabled: true, embeddingModel: "embedder-a")
        let fixture = Fixture(settings: settings)
        let subject = await makeTestSubject(fixture, models: ["embedder-a"])

        subject.viewModel.searchAddress = "https://search.example"
        await subject.serverAddressesEditedAction()
        #expect(fixture.meaningFile.all.isEmpty)

        subject.viewModel.ollamaAddress = "https://b.example"
        await subject.serverAddressesEditedAction()

        #expect(fixture.meaningFile.all.first == .some(nil))
        #expect(fixture.settingsStore.settings.isMeaningSearchEnabled)
    }
}
