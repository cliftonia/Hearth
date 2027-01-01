import SwiftUI
import UIKit

/// The clipboard as the screens use it: read for a saved prompt's blank, written by every Copy button.
///
/// Presenters are handed one, and views that have no presenter read it from the environment, so that a test can
/// stand in for the system's and nothing on a screen reaches for the pasteboard itself.
struct Clipboard {
    /// The text on the clipboard, if it holds any. Reading it tells the user that something was pasted.
    var text: @MainActor () -> String?
    /// Puts text on the clipboard, in place of whatever it held.
    var copy: @MainActor (String) -> Void
    /// Puts a picture on the clipboard, in place of whatever it held.
    var copyImage: @MainActor (UIImage) -> Void

    /// The system's clipboard.
    static let system = Clipboard(
        text: { UIPasteboard.general.string },
        copy: { UIPasteboard.general.string = $0 },
        copyImage: { UIPasteboard.general.image = $0 }
    )
}

extension EnvironmentValues {
    /// The clipboard the Copy buttons write to, handed down by the root view.
    @Entry var clipboard: Clipboard = .system
}
