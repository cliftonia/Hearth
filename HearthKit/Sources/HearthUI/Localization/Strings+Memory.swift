import Foundation

// Learning ways of working from one chat, and tidying the list of memories in the settings.
// swiftlint:disable line_length
extension Strings {
    static let learnFromChat = String(localized: "memory.learn", defaultValue: "Learn from this chat", bundle: .module)
    static let memoryLearning = String(localized: "memory.learn.working", defaultValue: "Learning from this chat…", bundle: .module)
    static let memoryNothingLearned = String(localized: "memory.learn.nothing", defaultValue: "Nothing new to learn from this chat.", bundle: .module)
    static let memoryFull = String(localized: "memory.error.full", defaultValue: "Memory is full. Delete a memory in Settings to make room.", bundle: .module)
    static let memoryNotStored = String(localized: "memory.error.notStored", defaultValue: "The memory could not be saved.", bundle: .module)

    static func memoryLearned(number: Int) -> String {
        String(localized: "memory.learn.learned", defaultValue: "Learned \(number) ways of working from this chat.", bundle: .module) // one: "Learned \(number) way of working from this chat."
    }

    static let tidyMemories = String(localized: "memory.tidy", defaultValue: "Tidy memories", bundle: .module)
    static let tidyMemoriesFooter = String(localized: "memory.tidy.footer", defaultValue: "Asks the model chosen in the chat to merge duplicates and drop memories that a later one contradicts. Nothing changes until you approve it.", bundle: .module)
    static let tidyWorking = String(localized: "memory.tidy.working", defaultValue: "Tidying…", bundle: .module)
    static let tidyNothing = String(localized: "memory.tidy.nothing", defaultValue: "Nothing to tidy.", bundle: .module)
    static let tidyDone = String(localized: "memory.tidy.done", defaultValue: "Memories tidied.", bundle: .module)
    static let tidyFailed = String(localized: "memory.tidy.failed", defaultValue: "Not every change could be saved. No memory was lost: check the list below.", bundle: .module)
    static let tidyApply = String(localized: "memory.tidy.apply", defaultValue: "Apply", bundle: .module)
    static let tidyRemoved = String(localized: "memory.tidy.removed", defaultValue: "Removed", bundle: .module)
    static let tidyNew = String(localized: "memory.tidy.new", defaultValue: "New", bundle: .module)
    static let tidyReviewFooter = String(localized: "memory.tidy.reviewFooter", defaultValue: "Apply removes the memories marked Removed and adds those marked New. Cancel changes nothing.", bundle: .module)

    static func tidyUnchanged(number: Int) -> String {
        String(localized: "memory.tidy.unchanged", defaultValue: "\(number) unchanged", bundle: .module)
    }

    static func tidyRemovedLabel(_ text: String) -> String {
        String(localized: "memory.tidy.removedLabel", defaultValue: "Removed: \(text)", bundle: .module)
    }

    static func tidyNewLabel(_ text: String) -> String {
        String(localized: "memory.tidy.newLabel", defaultValue: "New: \(text)", bundle: .module)
    }
}
// swiftlint:enable line_length
