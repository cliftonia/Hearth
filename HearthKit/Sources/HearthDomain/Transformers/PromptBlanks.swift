import Foundation

/// Finds and fills the blanks of a saved prompt, each written as a name between doubled braces: `{{topic}}`.
///
/// A name is one to thirty letters, digits, spaces, hyphens or underscores once the spaces around it are taken off,
/// and is the same name whatever its case. Anything else between braces is plain text and is left as it is written.
/// Three names are filled in by the app and never asked for: `date`, `time` and `clipboard`.
public struct PromptBlanks: Sendable {
    /// The most characters a blank's name may hold.
    public static let maximumNameLength = 30

    /// What the app fills in for itself, already written out as it is to appear.
    public struct BuiltIns: Sendable, Equatable {
        /// Today's date, written out: "30 December 2026".
        public let date: String
        /// The time now, in the short style: "14:05".
        public let time: String
        /// The text on the clipboard, empty when it holds none or the prompt does not ask for it.
        public let clipboard: String

        public init(date: String, time: String, clipboard: String) {
            self.date = date
            self.time = time
            self.clipboard = clipboard
        }

        /// The date and time of a moment, written as the given locale writes them in the given time zone.
        public init(now: Date, clipboard: String, locale: Locale = .current, timeZone: TimeZone = .current) {
            date = now.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: locale, timeZone: timeZone))
            time = now.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone))
            self.clipboard = clipboard
        }
    }

    /// The names the app fills in for itself, as they are written in lower case.
    private enum BuiltInKind: String, CaseIterable {
        case date
        case time
        case clipboard
    }

    public init() {}

    /// The blanks to ask the user for, in the order they first appear. A name used again, in whatever case, is
    /// listed once, as it was first written; the names the app fills in for itself are left out.
    public func names(in text: String) -> [String] {
        var seen = Set(BuiltInKind.allCases.map(\.rawValue))
        return allNames(in: text).filter { seen.insert($0.lowercased()).inserted }
    }

    /// Whether the text asks for what is on the clipboard, which is not to be read unless it does.
    public func usesClipboard(in text: String) -> Bool {
        allNames(in: text).contains { $0.lowercased() == BuiltInKind.clipboard.rawValue }
    }

    /// The text with every blank filled: the app's own from `builtIns`, the others from `values` by name, whatever
    /// its case. A blank with no value is filled with nothing. What is filled in is not read again for blanks.
    public func filling(_ text: String, with values: [String: String], builtIns: BuiltIns) -> String {
        let values = Dictionary(values.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
        return text.replacing(Self.pattern) { match in
            guard let name = name(from: match.output.1)?.lowercased() else {
                return String(match.output.0)
            }
            guard let builtIn = BuiltInKind(rawValue: name) else {
                return values[name] ?? ""
            }
            switch builtIn {
            case .date:
                return builtIns.date
            case .time:
                return builtIns.time
            case .clipboard:
                return builtIns.clipboard
            }
        }
    }

    /// Doubled braces with no brace between them: what may be a blank. The braces are written by their code
    /// points, `7B` opening and `7D` closing.
    private static var pattern: Regex<(Substring, Substring)> {
        #/\x7B\x7B([^\x7B\x7D]*)\x7D\x7D/#
    }

    /// The name of every blank in the text, in order, repeats and the app's own among them.
    private func allNames(in text: String) -> [String] {
        text.matches(of: Self.pattern).compactMap { name(from: $0.output.1) }
    }

    /// The name written between a pair of braces, trimmed, or `nil` if what is written there is not a name.
    private func name(from content: Substring) -> String? {
        let name = content.trimmingCharacters(in: .whitespaces)
        let isName = name.allSatisfy { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" || $0 == "_" }
        return isName && (1...Self.maximumNameLength).contains(name.count) ? name : nil
    }
}
