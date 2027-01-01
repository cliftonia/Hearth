import Foundation

// A project's reference files: their list in the project sheet, why a file was not added, and the passages a reply
// cited, under the reply and in a chat that is shared.
// swiftlint:disable line_length
extension Strings {
    static let projectFilesRefused = String(localized: "project.files.refused", defaultValue: "Some files were not added", bundle: .module)
    static let projectFilesTooLargeToSync = String(localized: "project.files.tooLargeToSync", defaultValue: "These files are too large to sync, so this project is kept on this device only.", bundle: .module)
    static let projectFileReady = String(localized: "project.files.ready", defaultValue: "Ready", bundle: .module)
    static let projectFileWaiting = String(localized: "project.files.waiting", defaultValue: "Waiting to be read", bundle: .module)
    static let fileSourcesHeading = String(localized: "fileSources.heading", defaultValue: "From your files:", bundle: .module)
    static let fileSourcesTitle = String(localized: "fileSources.title", defaultValue: "From your files", bundle: .module)
    static let fileSourceGone = String(localized: "fileSources.gone", defaultValue: "This file is no longer in the project. This is how the passage began.", bundle: .module)
    static let fileSourceElsewhere = String(localized: "fileSources.elsewhere", defaultValue: "This passage was not found in the file as it is now. This is how it began.", bundle: .module)

    static func removeFileNamed(_ name: String) -> String {
        String(localized: "project.files.remove", defaultValue: "Remove \(name)", bundle: .module)
    }

    static func projectFilesCount(_ number: Int) -> String {
        String(localized: "project.files.count", defaultValue: "Reference files · \(number)", bundle: .module)
    }

    static func projectFileWords(_ number: Int) -> String {
        String(localized: "project.files.words", defaultValue: "\(number) words", bundle: .module) // one: "\(number) word"
    }

    static func projectFilePages(_ number: Int) -> String {
        String(localized: "project.files.pages", defaultValue: "\(number) pages", bundle: .module) // one: "\(number) page"
    }

    static func projectFileReading(number: Int, total: Int) -> String {
        String(localized: "project.files.reading", defaultValue: "Reading… \(number) of \(total) passages", bundle: .module)
    }

    /// A file's size and how its reading stands, on one line.
    static func projectFileDetail(size: String, state: String) -> String {
        String(localized: "project.files.detail", defaultValue: "\(size) · \(state)", bundle: .module)
    }

    static func fileRefusedUnreadable(_ name: String) -> String {
        String(localized: "project.files.refused.unreadable", defaultValue: "“\(name)” could not be read.", bundle: .module)
    }

    static func fileRefusedNotText(_ name: String) -> String {
        String(localized: "project.files.refused.notText", defaultValue: "“\(name)” is not a text file.", bundle: .module)
    }

    static func fileRefusedScanned(_ name: String) -> String {
        String(localized: "project.files.refused.scanned", defaultValue: "“\(name)” is a scanned PDF with no text to read.", bundle: .module)
    }

    static func fileRefusedEmpty(_ name: String) -> String {
        String(localized: "project.files.refused.empty", defaultValue: "“\(name)” has no text in it.", bundle: .module)
    }

    static func fileRefusedTooLong(_ name: String) -> String {
        String(localized: "project.files.refused.tooLong", defaultValue: "“\(name)” is too long. A file can hold up to 5 million characters of text.", bundle: .module)
    }

    /// How many more files were refused than the notice names.
    static func filesRefusedMore(_ number: Int) -> String {
        String(localized: "project.files.refused.more", defaultValue: "And \(number) more.", bundle: .module)
    }

    static func fileSourcePage(_ number: Int) -> String {
        String(localized: "fileSources.page", defaultValue: "p. \(number)", bundle: .module)
    }

    static func fileSourcePassage(_ number: Int) -> String {
        String(localized: "fileSources.passage", defaultValue: "passage \(number)", bundle: .module)
    }

    /// A cited passage as it is listed: the file's name and where in it the passage is.
    static func fileSource(name: String, place: String) -> String {
        String(localized: "fileSources.item", defaultValue: "\(name), \(place)", bundle: .module)
    }

    /// A cited passage as it is read aloud.
    static func fileSourceLabel(number: Int, name: String, place: String) -> String {
        String(localized: "fileSources.label", defaultValue: "Passage \(number): \(name), \(place)", bundle: .module)
    }
}
// swiftlint:enable line_length
