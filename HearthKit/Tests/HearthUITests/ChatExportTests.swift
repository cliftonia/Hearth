import CoreGraphics
import Foundation
import HearthDomain
@testable import HearthUI
import os
import Testing

/// What a device that cannot write a chat's file throws.
struct ExportDiskFull: Error {}

/// What the device was asked while a chat's file was made, and how a test has it answer.
struct ExportState: Sendable {
    /// The pages handed to the printer, and the files written, by name.
    var printed: [String] = []
    var written: [String: Data] = [:]
    var removed: [URL] = []
    var failsWriting = false
    /// Whether the printer is kept from finishing.
    var isHeld = false
}

/// Sharing the open chat as a file, from Share in its menu.
@MainActor
struct ChatExportTests {
    /// The chat presenter open on a chat, over a device whose printing and writing a test watches and sets.
    @MainActor
    final class Fixture {
        nonisolated static let pdf = Data("%PDF-test".utf8)
        let state = OSAllocatedUnfairLock(initialState: ExportState())
        let chat = Conversation(title: "Tea: a/b", messages: [Message(role: .user, text: "Which tea?"), Message(role: .assistant, text: "**Green.**")])

        func makeTestSubject() -> ChatPresenter {
            let state = state
            var dependencies = PresenterFixtures.chatDependencies()
            dependencies.now = { PresenterFixtures.moment }
            dependencies.chatFiles = ChatFileExporter(
                renderPDF: { html in
                    state.withLock { $0.printed.append(html) }
                    while state.withLock({ $0.isHeld }) {
                        try? await Task.sleep(for: .milliseconds(5))
                    }
                    return Fixture.pdf
                },
                write: { data, name in
                    try state.withLock { state in
                        if state.failsWriting {
                            throw ExportDiskFull()
                        }
                        state.written[name] = data
                    }
                    return URL(filePath: "/tmp/exports/\(name)")
                },
                remove: { url in state.withLock { $0.removed.append(url) } }
            )
            let subject = ChatPresenter(dependencies: dependencies)
            subject.viewModel.conversation = chat
            return subject
        }

        /// Waits until the printer has been handed a page.
        func waitForPrinter() async {
            while state.withLock({ $0.printed.isEmpty }) {
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
    }

    @Test func `a web page is written as the chat's page, under a name made from its title, and shared`() async throws {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()

        await subject.shareChatFileAction(.webPage)

        let state = fixture.state.withLock { $0 }
        let page = String(decoding: try #require(state.written["Tea a b.html"]), as: UTF8.self)
        #expect(page.contains("<h1>Tea: a/b</h1>"))
        #expect(page.contains("<p><strong>Green.</strong></p>"))
        #expect(page.contains(Strings.exportFooter(date: PresenterFixtures.moment.formatted(date: .long, time: .shortened))))
        #expect(state.printed.isEmpty)
        #expect(subject.viewModel.sharedChatFile == URL(filePath: "/tmp/exports/Tea a b.html"))
        #expect(!subject.viewModel.isMakingChatFile)
        #expect(subject.viewModel.error == nil)
    }

    @Test func `a PDF is printed from the same page, and what the printer made is written and shared`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()

        await subject.shareChatFileAction(.pdf)

        let state = fixture.state.withLock { $0 }
        #expect(state.printed.count == 1)
        #expect(state.printed.first?.contains("<h1>Tea: a/b</h1>") == true)
        #expect(state.written == ["Tea a b.pdf": Fixture.pdf])
        #expect(subject.viewModel.sharedChatFile == URL(filePath: "/tmp/exports/Tea a b.pdf"))
    }

    @Test func `a chat with no title, a private one included, is shared under the fallback name`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        subject.viewModel.conversation = Conversation(messages: fixture.chat.messages, isPrivate: true, isImported: true)

        await subject.shareChatFileAction(.webPage)

        #expect(fixture.state.withLock { Array($0.written.keys) } == ["\(Strings.exportFileName).html"])
    }

    @Test func `a file that cannot be written is said so, with no retry, and nothing is shared`() async {
        let fixture = Fixture()
        fixture.state.withLock { $0.failsWriting = true }
        let subject = fixture.makeTestSubject()

        await subject.shareChatFileAction(.pdf)

        #expect(subject.viewModel.error == ErrorViewConfiguration(message: Strings.errorExportFailed, retryActionLabel: nil))
        #expect(subject.viewModel.sharedChatFile == nil)
        #expect(!subject.viewModel.isMakingChatFile)
    }

    @Test func `while a file is being made the menu is told, and asking again makes no second file`() async {
        let fixture = Fixture()
        fixture.state.withLock { $0.isHeld = true }
        let subject = fixture.makeTestSubject()

        let making = Task { await subject.shareChatFileAction(.pdf) }
        await fixture.waitForPrinter()
        #expect(subject.viewModel.isMakingChatFile)
        await subject.shareChatFileAction(.webPage)
        fixture.state.withLock { $0.isHeld = false }
        await making.value

        #expect(fixture.state.withLock { Array($0.written.keys) } == ["Tea a b.pdf"])
        #expect(!subject.viewModel.isMakingChatFile)
    }

    @Test func `while a file is with the share sheet no other is made, and once the sheet has closed one can be`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        await subject.shareChatFileAction(.webPage)
        #expect(!subject.canShareChatFile)

        await subject.shareChatFileAction(.pdf)
        #expect(fixture.state.withLock { Array($0.written.keys) } == ["Tea a b.html"])

        await subject.chatFileShareEndedAction()
        #expect(subject.canShareChatFile)
        await subject.shareChatFileAction(.pdf)
        #expect(fixture.state.withLock { $0.written.keys.sorted() } == ["Tea a b.html", "Tea a b.pdf"])
    }

    @Test func `opening another chat gives the file up: nothing is shared, and what was written is removed`() async {
        let fixture = Fixture()
        fixture.state.withLock { $0.isHeld = true }
        let subject = fixture.makeTestSubject()

        let making = Task { await subject.shareChatFileAction(.pdf) }
        await fixture.waitForPrinter()
        await subject.newChatAction()
        #expect(!subject.viewModel.isMakingChatFile)
        fixture.state.withLock { $0.isHeld = false }
        await making.value

        #expect(subject.viewModel.sharedChatFile == nil)
        #expect(subject.viewModel.error == nil)
        #expect(fixture.state.withLock { $0.written.isEmpty })
    }

    @Test func `the file is removed once the share sheet has closed`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        await subject.shareChatFileAction(.webPage)

        await subject.chatFileShareEndedAction()

        #expect(subject.viewModel.sharedChatFile == nil)
        #expect(fixture.state.withLock { $0.removed } == [URL(filePath: "/tmp/exports/Tea a b.html")])
    }
}

/// The device's own printing and keeping of a chat's file.
@MainActor
struct ChatFileExporterTests {
    @Test(arguments: [("US", PaperKind.letter), ("ca", .letter), ("DE", .a4), ("NZ", .a4), (nil, .a4)] as [(String?, PaperKind)])
    func `a region prints on its own paper`(region: String?, paper: PaperKind) {
        #expect(PaperKind(regionCode: region) == paper)
    }

    @Test func `a long page is printed as a PDF of several sheets of the paper asked for`() async throws {
        let paragraphs = (1...200).map { "<p>Paragraph \($0) of a long chat that runs over more than one sheet.</p>" }.joined()

        let data = try await WebPagePDF.data(fromHTML: "<!DOCTYPE html><html><body>\(paragraphs)</body></html>", paper: .a4)

        let document = try #require(CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init))
        #expect(document.numberOfPages > 1)
        #expect(document.page(at: 1)?.getBoxRect(.mediaBox).size == PaperKind.a4.size)
    }

    @Test func `a page that never loads is given up when its time is out`() async {
        await #expect(throws: PageLoad.TimedOut.self) {
            try await PageLoad().finish(within: .milliseconds(20)) {}
        }
    }

    @Test func `only the page itself is loaded, and only once`() {
        let page = URL(string: "about:blank")
        #expect(PageLoad.isPageItself(page, hasBegun: false))
        #expect(!PageLoad.isPageItself(page, hasBegun: true))
        #expect(!PageLoad.isPageItself(URL(string: "https://example.com/"), hasBegun: false))
        #expect(!PageLoad.isPageItself(nil, hasBegun: false))
    }

    @Test func `a page that asks to go elsewhere is still printed, where it is`() async throws {
        let html = "<!DOCTYPE html><html><head><meta http-equiv=\"refresh\" content=\"0;url=about:blank\"></head><body><p>Here.</p></body></html>"

        let data = try await WebPagePDF.data(fromHTML: html, paper: .letter)

        let document = try #require(CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init))
        #expect(document.numberOfPages == 1)
        #expect(document.page(at: 1)?.getBoxRect(.mediaBox).size == PaperKind.letter.size)
    }

    @Test func `a share is said to have ended once: when it is told so, or when the sheet that held it is let go`() async {
        let count = OSAllocatedUnfairLock(initialState: 0)
        var told: ShareEnding? = ShareEnding { count.withLock { $0 += 1 } }
        told?.end()
        told?.end()
        told = nil
        // Never told: the sheet went away with the screen it stood over.
        var dropped: ShareEnding? = ShareEnding { count.withLock { $0 += 1 } }
        #expect(dropped != nil)
        dropped = nil

        while count.withLock({ $0 }) < 2 {
            await Task.yield()
        }
        try? await Task.sleep(for: .milliseconds(20))
        #expect(count.withLock { $0 } == 2)
    }

    @Test func `a file is written where shared files wait, alone there, and goes when removed`() async throws {
        let files = ChatFileExporter.live()

        let first = try await files.write(Data("one".utf8), "First.html")
        let second = try await files.write(Data("two".utf8), "Second.html")

        #expect(!FileManager.default.fileExists(atPath: first.path()))
        #expect(try Data(contentsOf: second) == Data("two".utf8))
        await files.remove(second)
        #expect(!FileManager.default.fileExists(atPath: second.path()))
    }
}
