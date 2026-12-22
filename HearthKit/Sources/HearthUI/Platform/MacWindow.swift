/// The arrangement a Mac's window is given, which an iPhone or iPad never uses: rows of navigation at the head of the
/// chat list and the user's own row at its foot, and a new chat's composer as a card with its choices beneath it.
enum MacWindow {
    /// Whether the app is laid out for a Mac's window.
    #if targetEnvironment(macCatalyst)
    static let isUsed = true
    #else
    static let isUsed = false
    #endif
}
