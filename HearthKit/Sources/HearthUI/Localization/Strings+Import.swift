import Foundation

// Bringing chats in from another app's export, in the settings.
// swiftlint:disable line_length
extension Strings {
    static let importChatGPT = String(localized: "import.chatGPT", defaultValue: "Import from ChatGPT", bundle: .module)
    static let importChatGPTDetail = String(localized: "import.chatGPTDetail", defaultValue: "In ChatGPT, open Settings, then Data controls, then Export data. Unzip the export and choose conversations.json.", bundle: .module)
    static let importFooter = String(localized: "import.footer", defaultValue: "Only the text of your chats is brought in, and it stays on this device unless you sync. Pictures and files are left out. Choosing the same file again adds nothing twice.", bundle: .module)
    static let importWorking = String(localized: "import.working", defaultValue: "Importing…", bundle: .module)
    static let importPicture = String(localized: "import.picture", defaultValue: "[picture]", bundle: .module)
    static let importNotAnExport = String(localized: "import.notAnExport", defaultValue: "That file is not a ChatGPT export. Choose conversations.json from the unzipped export.", bundle: .module)
    static let importUnreadableFile = String(localized: "import.unreadableFile", defaultValue: "The file could not be read.", bundle: .module)
    static let importFileTooLarge = String(localized: "import.fileTooLarge", defaultValue: "The file is too large to import.", bundle: .module)
    static let importSaveFailed = String(localized: "import.saveFailed", defaultValue: "Not every chat could be saved. Choose the file again to carry on.", bundle: .module)

    static func imported(number: Int) -> String {
        String(localized: "import.imported", defaultValue: "Imported \(number) chats.", bundle: .module) // one: "Imported \(number) chat."
    }

    static func importAlreadyHere(number: Int) -> String {
        String(localized: "import.alreadyHere", defaultValue: "\(number) were already here.", bundle: .module) // one: "\(number) was already here."
    }

    static func importUnreadable(number: Int) -> String {
        String(localized: "import.unreadable", defaultValue: "\(number) could not be read.", bundle: .module)
    }

    static func importCapped(number: Int) -> String {
        String(localized: "import.capped", defaultValue: "Only \(number) chats are brought in at a time. Choose the file again for the rest.", bundle: .module)
    }
}
// swiftlint:enable line_length
