import SwiftUI
import WebKit

/// Epic's own login page, and what comes of it.
struct EpicSignIn: View {
    let store: EpicStore
    let done: () -> Void
    @State private var problem: String?
    /// Which try this is. A code is good for one, so another starts again from an empty page.
    @State private var attempt = 0
    @State private var isAtWork = false

    var body: some View {
        if let problem {
            VStack(spacing: 14) {
                Text(problem).font(.system(size: 13)).multilineTextAlignment(.center).frame(maxWidth: 380)
                Button("Try Again") { (self.problem, attempt) = (nil, attempt + 1) }
            }
        } else if isAtWork {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Signing in…").font(.system(size: 13)).foregroundStyle(.secondary)
            }
        } else {
            EpicLoginPage { finish(with: $0) } failed: { problem = EpicProblem.offline.localizedDescription }.id(attempt)
        }
    }

    private func finish(with code: String) {
        guard !isAtWork else { return }
        isAtWork = true
        Task {
            defer { isAtWork = false }
            do {
                try await store.signIn(with: code)
                done()
            } catch { problem = "Epic Games couldn't sign you in. \(error.localizedDescription)" }
        }
    }
}

/// The page, forgotten as soon as it is closed: no cookies are kept, so disconnecting is signing out. It is Epic's to
/// run. Port only looks at the address it is on, and reads the page it ends on.
private struct EpicLoginPage: NSViewRepresentable {
    let found: (String) -> Void
    let failed: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(found: found, failed: failed) }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let page = WKWebView(frame: .zero, configuration: configuration)
        (page.navigationDelegate, page.uiDelegate) = (context.coordinator, context.coordinator)
        page.load(URLRequest(url: EpicStore.signInPage))
        return page
    }

    func updateNSView(_ page: WKWebView, context: Context) {}

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let found: (String) -> Void
        private let failed: () -> Void
        private var isDone = false

        init(found: @escaping (String) -> Void, failed: @escaping () -> Void) { (self.found, self.failed) = (found, failed) }

        func webView(_ page: WKWebView, didFinish navigation: WKNavigation!) {
            guard !isDone, EpicStore.isCodePage(page.url) else { return }
            Task {
                let text = try? await page.evaluateJavaScript("document.body.innerText") as? String
                guard !isDone, let code = text.flatMap(EpicStore.code) else { return }
                isDone = true
                found(code)
            }
        }

        func webView(_ page: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            // A page that gave way to the next one also ends up here, and so does one in a window of its own.
            let error = error as NSError
            if error.domain == NSURLErrorDomain, error.code != NSURLErrorCancelled, !(page.superview is WKWebView) { failed() }
        }

        /// Signing in with another company's account opens a window. It gets one inside the page, which it closes itself.
        func webView(_ page: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            let window = WKWebView(frame: page.bounds, configuration: configuration)
            window.autoresizingMask = [.width, .height]
            (window.navigationDelegate, window.uiDelegate) = (self, self)
            page.addSubview(window)
            return window
        }

        func webViewDidClose(_ window: WKWebView) { if window.superview is WKWebView { window.removeFromSuperview() } }
    }
}
