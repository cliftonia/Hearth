import SwiftUI
import UIKit

/// The place the system's share sheet opens from when a file has been made to share: set behind the control that
/// asked for the file, it takes no touches and draws nothing.
///
/// `ShareLink` shares what is ready when it is tapped. A file that takes a moment to make is shared from here once it
/// is there: the sheet opens for each new file, pointing at this view where the system shows it as a popover, as on an
/// iPad and a Mac.
struct ShareSheetAnchor: UIViewRepresentable {
    /// The file to share; `nil` when there is none.
    let file: URL?
    /// Told once the share sheet has closed, whatever was done with the file, or if it could not be opened.
    let onEnd: @MainActor @Sendable () -> Void

    /// Remembers the file whose sheet is open, so that it is opened once however often the view is drawn.
    final class Coordinator {
        var shownFile: URL?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        let coordinator = context.coordinator
        guard let file, coordinator.shownFile != file else {
            coordinator.shownFile = file
            return
        }
        coordinator.shownFile = file
        // A sheet cannot be opened while the views are being drawn, so it is opened just after.
        Task { @MainActor in
            Self.present(file, from: view, onEnd: onEnd)
        }
    }

    private static func present(_ file: URL, from view: UIView, onEnd: @escaping @MainActor @Sendable () -> Void) {
        guard var presenter = view.window?.rootViewController else {
            onEnd()
            return
        }
        while let presented = presenter.presentedViewController {
            presenter = presented
        }
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = view.bounds
        // The sheet holds the ending, and the ending tells when it is let go, so the sheet going away by any road
        // is told: closed by the user, or taken down with a screen it stood over, which calls no completion.
        let ending = ShareEnding(onEnd)
        sheet.completionWithItemsHandler = { _, _, _, _ in ending.end() }
        presenter.present(sheet, animated: true)
    }
}

/// Tells once that a share has ended: when it is said to have, or else when the last thing that held it lets it go.
final class ShareEnding {
    private let onEnd: @MainActor @Sendable () -> Void
    private var hasEnded = false

    init(_ onEnd: @escaping @MainActor @Sendable () -> Void) {
        self.onEnd = onEnd
    }

    deinit {
        end()
    }

    func end() {
        guard !hasEnded else {
            return
        }
        hasEnded = true
        Task { @MainActor [onEnd] in onEnd() }
    }
}
