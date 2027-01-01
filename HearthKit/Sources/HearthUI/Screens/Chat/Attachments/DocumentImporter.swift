import HearthDomain
import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// Presents the system's file picker for PDFs and files of text (plain text, Markdown, code, JSON, XML, CSV,
    /// RTF and web pages), several at a time, and hands back the text read from those it could read, with the
    /// rest and why each was not.
    func documentImporter(isPresented: Binding<Bool>, importAction: @escaping @MainActor (DocumentLoadResult) -> Void) -> some View {
        let kinds: [UTType] = [.pdf, .text, .rtf, .html, .json, .xml, .commaSeparatedText, .tabSeparatedText, .sourceCode, .yaml]
        return fileImporter(isPresented: isPresented, allowedContentTypes: kinds, allowsMultipleSelection: true) { result in
            // Cancelling the picker reports a failure; there is nothing to read either way.
            let urls = (try? result.get()) ?? []
            Task {
                importAction(await DocumentLoader.load(from: urls))
            }
        }
    }
}
