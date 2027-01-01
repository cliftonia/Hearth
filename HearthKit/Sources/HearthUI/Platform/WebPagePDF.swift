import UIKit
import WebKit

/// The paper a PDF is laid out on.
enum PaperKind: Sendable {
    case a4
    case letter

    /// The regions that print on Letter, as the Unicode region data lists them; everywhere else prints on A4.
    private static let letterRegions: Set<String> = ["BZ", "CA", "CL", "CO", "CR", "GT", "MX", "NI", "PA", "PH", "PR", "SV", "US", "VE"]

    /// The paper of a region, given by its two-letter code; A4 where the region is not known.
    init(regionCode: String?) {
        self = regionCode.map { Self.letterRegions.contains($0.uppercased()) } == true ? .letter : .a4
    }

    /// The sheet's size in points, upright.
    var size: CGSize {
        switch self {
        case .a4:
            CGSize(width: 595, height: 842)
        case .letter:
            CGSize(width: 612, height: 792)
        }
    }
}

/// Prints a web page as a PDF, page by page, without showing it.
///
/// The page is loaded into a web view that is never on screen, runs no script and keeps nothing, and is then drawn
/// through the system's print layout, which breaks it into sheets. The web view is held to the light appearance, so a
/// page that follows the reader's theme is printed light whatever the device is set to.
@MainActor
enum WebPagePDF {
    /// The blank edge left around each sheet, in points: two thirds of an inch.
    private static let margin: CGFloat = 48
    /// How long a page may take to load before the PDF is given up as one that could not be made.
    private static let loadLimit: Duration = .seconds(30)

    /// - Parameter html: The whole page. It is loaded with no address of its own, so it can reach nothing relative to one.
    static func data(fromHTML html: String, paper: PaperKind) async throws -> Data {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let webView = WKWebView(frame: CGRect(origin: .zero, size: paper.size), configuration: configuration)
        webView.overrideUserInterfaceStyle = .light
        let load = PageLoad()
        webView.navigationDelegate = load
        try await load.finish(within: loadLimit) { webView.loadHTMLString(html, baseURL: nil) }

        let renderer = SheetRenderer(paperRect: CGRect(origin: .zero, size: paper.size), margin: margin)
        renderer.addPrintFormatter(webView.viewPrintFormatter(), startingAtPageAt: 0)
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, renderer.paperRect, nil)
        renderer.prepare(forDrawingPages: NSRange(location: 0, length: renderer.numberOfPages))
        for page in 0..<renderer.numberOfPages {
            UIGraphicsBeginPDFPage()
            renderer.drawPage(at: page, in: UIGraphicsGetPDFContextBounds())
        }
        UIGraphicsEndPDFContext()
        return data as Data
    }
}

/// The print layout for sheets of one size with the same blank edge all round.
private final class SheetRenderer: UIPrintPageRenderer {
    private let sheet: CGRect
    private let margin: CGFloat

    init(paperRect: CGRect, margin: CGFloat) {
        sheet = paperRect
        self.margin = margin
        super.init()
    }

    override var paperRect: CGRect { sheet }
    override var printableRect: CGRect { sheet.insetBy(dx: margin, dy: margin) }
}

/// Waits for a web view to finish loading one page, or to fail at it, and lets it load nothing else.
@MainActor
final class PageLoad: NSObject {
    /// What a page that has not loaded in the time allowed throws.
    struct TimedOut: Error {}

    private var continuation: CheckedContinuation<Void, any Error>?
    /// Whether the page itself has begun to load, after which nothing more may.
    private var hasBegun = false

    /// Starts the load and returns once the page, with its pictures, is there. Giving the task up ends the wait, and
    /// so does the time allowed running out, so that whatever waits on the page is never left waiting.
    func finish(within limit: Duration, _ start: () -> Void) async throws {
        let timeout = Task {
            try? await Task.sleep(for: limit)
            if !Task.isCancelled {
                end(with: .failure(TimedOut()))
            }
        }
        defer { timeout.cancel() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                if Task.isCancelled {
                    end(with: .failure(CancellationError()))
                } else {
                    start()
                }
            }
        } onCancel: {
            Task { @MainActor in self.end(with: .failure(CancellationError())) }
        }
    }

    /// Whether a load is the page itself: the first thing the web view is asked for, which a page given as text
    /// loads as `about:blank`. A link, a redirect or a refresh written into the page is none of that.
    nonisolated static func isPageItself(_ url: URL?, hasBegun: Bool) -> Bool {
        !hasBegun && url?.absoluteString == "about:blank"
    }

    /// Ends the wait once, however often the web view reports.
    private func end(with result: Result<Void, any Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }
}

extension PageLoad: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard Self.isPageItself(navigationAction.request.url, hasBegun: hasBegun) else {
            return .cancel
        }
        hasBegun = true
        return .allow
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
        end(with: .success(()))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: any Error) {
        end(with: .failure(error))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: any Error) {
        end(with: .failure(error))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        end(with: .failure(CancellationError()))
    }
}
