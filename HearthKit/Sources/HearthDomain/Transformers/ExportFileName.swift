import Foundation

/// The name a shared chat's file is given, made from the chat's title so that it is safe wherever the file ends up.
public enum ExportFileName {
    /// The most characters of the title a file name keeps.
    static let maximumLength = 60
    /// The most bytes of the title a file name keeps. A file system allows a name 255, and a character of some
    /// scripts takes a dozen, so the count of characters alone does not keep a name inside that.
    static let maximumBytes = 200
    /// The names Windows keeps for its devices, whatever their case: a file of such a name cannot be saved there.
    static let reservedNames: Set<String> = Set(["con", "prn", "aux", "nul"] + (1...9).flatMap { ["com\($0)", "lpt\($0)"] })

    /// The title as a file name without its extension: letters, their marks and digits of any script, hyphens and
    /// underscores are kept, and everything else (slashes, dots, colons, emoji) becomes a space. Runs of spaces are
    /// made one, and the name is cut to `maximumLength` characters and then to `maximumBytes` bytes. Hyphens at the
    /// beginning are dropped, so the name is never read as an option, and a name Windows keeps for a device is
    /// given an underscore before it.
    ///
    /// The title is read scalar by scalar: a slash joined to a letter before it is one character to Swift, and would
    /// be kept with the letter if characters were what was asked.
    ///
    /// - Parameter fallback: The name used when no letter or digit of the title is left.
    public static func stem(from title: String, fallback: String) -> String {
        let kept = title.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" ? $0 : " " }
        // The spaces are closed up scalar by scalar too: one that follows a joining letter is no space to Swift.
        let words = kept.split(separator: " ").map { String(String.UnicodeScalarView($0)) }
        var stem = String(words.joined(separator: " ").prefix(maximumLength))
        while stem.utf8.count > maximumBytes {
            stem.removeLast()
        }
        stem = String(stem.trimmingCharacters(in: .whitespaces).drop { $0 == "-" }).trimmingCharacters(in: .whitespaces)
        // Marks alone are no name: a character counts only if it begins with a letter or a digit.
        guard stem.contains(where: { $0.isLetter || $0.isNumber }) else {
            return fallback
        }
        return reservedNames.contains(stem.lowercased()) ? "_" + stem : stem
    }
}
