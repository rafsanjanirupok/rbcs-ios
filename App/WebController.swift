import UIKit
import WebKit

/// The one web page view of the app. It opens RBCS only; every other address goes to Safari.
final class WebController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    static let host = "rbcs.rafsanjanirupok.com"
    weak var shell: ShellController?
    private(set) var webView: WKWebView?
    var start = "/"
    private var bar: UIStatusBarStyle = .default
    private var loaded = false
    private var notice: UIView?
    private var files: [ObjectIdentifier: URL] = [:]

    override var preferredStatusBarStyle: UIStatusBarStyle { bar }
    func setStatusBarStyle(_ style: UIStatusBarStyle) { bar = style; setNeedsStatusBarAppearanceUpdate() }

    override func loadView() {
        let set = WKWebViewConfiguration()
        set.applicationNameForUserAgent = "RBCSApp/1"
        set.allowsInlineMediaPlayback = true
        let ears = Ears(self)
        // The menus' script runs in the app's own world: scripts of the page can neither see nor call it.
        set.userContentController.add(ears, contentWorld: .defaultClient, name: "rbcs")
        set.userContentController.add(ears, contentWorld: .page, name: "rbcsPrint")
        set.userContentController.addUserScript(WKUserScript(source: Self.script("page"), injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
        set.userContentController.addUserScript(WKUserScript(source: Self.script("print"), injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        let page = WKWebView(frame: .zero, configuration: set)
        page.navigationDelegate = self
        page.uiDelegate = self
        page.allowsBackForwardNavigationGestures = true
        page.scrollView.keyboardDismissMode = .interactive
        page.isOpaque = false
        page.backgroundColor = .clear
        page.scrollView.backgroundColor = .clear
        let pull = UIRefreshControl()
        pull.addAction(UIAction { [weak page] _ in page?.reload() }, for: .valueChanged)
        page.scrollView.refreshControl = pull
        webView = page
        view = page
        load(start)
    }

    private static func script(_ name: String) -> String {
        Bundle.main.url(forResource: name, withExtension: "js").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }

    func load(_ path: String) {
        guard let url = URL(string: "https://\(Self.host)\(path)") else { return }
        go(url)
    }

    /// Presses something in the page for the menus (window.rbcs in page.js).
    func run(_ act: String, _ values: String...) {
        webView?.callAsyncJavaScript("window.rbcs?.[act]?.(...values)", arguments: ["act": act, "values": values], in: nil, in: .defaultClient)
    }

    private func go(_ url: URL) {
        notice?.removeFromSuperview()
        notice = nil
        webView?.load(URLRequest(url: url))
    }

    private static func isOurs(_ url: URL) -> Bool { url.scheme == "https" && url.host() == host }

    // MARK: What the page says

    fileprivate func hear(_ message: WKScriptMessage) {
        let from = message.frameInfo
        guard from.isMainFrame, from.securityOrigin.protocol == "https", from.securityOrigin.host == Self.host else { return }
        if message.name == "rbcsPrint" { return printPage(message.body as? String ?? "RBCS") }
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        if type == "modal" { shell?.setModal(body["open"] as? Bool ?? false); return }
        guard type == "page", let data = try? JSONSerialization.data(withJSONObject: body), let page = try? JSONDecoder().decode(Page.self, from: data) else { return }
        Words.bangla = page.lang == "bn"
        shell?.show(page)
        if let menus = page.menus { Watch.shared.signedIn(page, menus) } else if page.path == "/login" { Watch.shared.signedOut() }
    }

    // MARK: Where it may go

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        if action.shouldPerformDownload { return ["blob", "data"].contains(url.scheme) || Self.isOurs(url) ? .download : .cancel }
        if let frame = action.targetFrame, !frame.isMainFrame { return .allow }
        if Self.isOurs(url) || url.scheme == "blob" || url.absoluteString == "about:blank" { return .allow }
        if action.navigationType == .linkActivated { outside(url) }
        return .cancel
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let sent = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
        return response.canShowMIMEType && !sent.hasPrefix("attachment") ? .allow : .download
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { Self.isOurs(url) || url.scheme == "blob" ? _ = webView.load(action.request) : outside(url) }
        return nil
    }

    private func outside(_ url: URL) {
        if ["https", "http", "mailto", "tel", "whatsapp"].contains(url.scheme) { UIApplication.shared.open(url) }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { shell?.setModal(false) }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        webView.scrollView.refreshControl?.endRefreshing()
        shell?.uncover()
    }

    /// The barcode scanner and voice messages of RBCS; iOS itself has already asked for the camera or microphone.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(origin.host == Self.host && frame.isMainFrame ? .grant : .deny)
    }

    // MARK: When it cannot load

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        webView.scrollView.refreshControl?.endRefreshing()
        let e = error as NSError
        // Cancelled by the next tap, sent to Safari, or turned into a download.
        guard !(e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled), !(e.domain == "WebKitErrorDomain" && e.code == 102) else { return }
        shell?.uncover()
        let target = e.userInfo[NSURLErrorFailingURLErrorKey] as? URL
        let title = say("Not connected", "সংযোগ নেই"), text = say("Check the internet and try again.", "ইন্টারনেট দেখে আবার চেষ্টা করুন।"), again = say("Try again", "আবার চেষ্টা করুন")
        if loaded { return ask(title, text, [Self.cancel, again]) { if $0 == 1, let target { self.go(target) } } }
        var empty = UIContentUnavailableConfiguration.empty()
        empty.image = UIImage(systemName: "wifi.slash")
        empty.text = title
        empty.secondaryText = text
        empty.button = .prominentGlass()
        empty.button.title = again
        empty.buttonProperties.primaryAction = UIAction { [weak self] _ in self.map { $0.load($0.start) } }
        notice?.removeFromSuperview()
        let sign = UIContentUnavailableView(configuration: empty)
        sign.backgroundColor = .systemBackground
        sign.frame = view.bounds
        sign.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(sign)
        notice = sign
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { webView.scrollView.refreshControl?.endRefreshing() }

    /// iOS took the page's memory while the app was away: without this the screen stays white.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    // MARK: Questions of the page

    private static var cancel: String { say("Cancel", "বাতিল") }
    private static var fine: String { say("OK", "ঠিক আছে") }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
        ask(nil, message, [Self.fine]) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
        ask(nil, message, [Self.cancel, Self.fine]) { completionHandler($0 == 1) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (String?) -> Void) {
        guard view.window != nil, presentedViewController == nil else { return completionHandler(nil) }
        let box = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        box.addTextField { $0.text = defaultText }
        box.addAction(UIAlertAction(title: Self.cancel, style: .cancel) { _ in completionHandler(nil) })
        box.addAction(UIAlertAction(title: Self.fine, style: .default) { [weak box] _ in completionHandler(box?.textFields?.first?.text ?? "") })
        present(box, animated: true)
    }

    /// An answer is always given: WebKit stops the app when it never comes.
    private func ask(_ title: String?, _ message: String, _ buttons: [String], then: @escaping (Int) -> Void) {
        guard view.window != nil, presentedViewController == nil else { return then(0) }
        let box = UIAlertController(title: title, message: message, preferredStyle: .alert)
        for (i, name) in buttons.enumerated() { box.addAction(UIAlertAction(title: name, style: name == Self.cancel ? .cancel : .default) { _ in then(i) }) }
        present(box, animated: true)
    }

    // MARK: Printing (slips, bills, reports): Apple's print sheet, which also saves a PDF

    private func printPage(_ title: String) {
        let done = { [weak self] in _ = self?.webView?.evaluateJavaScript("window.dispatchEvent(new Event('afterprint'))", completionHandler: nil) }
        guard let webView, view.window != nil, presentedViewController == nil else { return done() }
        let sheet = UIPrintInteractionController.shared
        let info = UIPrintInfo.printInfo()
        info.jobName = title
        info.outputType = .general
        sheet.printInfo = info
        sheet.printFormatter = webView.viewPrintFormatter()
        let finished: UIPrintInteractionController.CompletionHandler = { _, _, _ in done() }
        if traitCollection.horizontalSizeClass == .compact { sheet.present(animated: true, completionHandler: finished) } else {
            sheet.present(from: CGRect(x: view.bounds.midX, y: view.safeAreaInsets.top + 8, width: 1, height: 1), in: view, animated: true, completionHandler: finished)
        }
    }

    // MARK: Downloads (exports, backups): saved, then Apple's share sheet

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: (suggestedFilename as NSString).lastPathComponent)
        files[ObjectIdentifier(download)] = file
        return file
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let file = files.removeValue(forKey: ObjectIdentifier(download)) else { return }
        let share = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        share.popoverPresentationController?.sourceView = view
        share.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        share.popoverPresentationController?.permittedArrowDirections = []
        share.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        present(share, animated: true)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        files.removeValue(forKey: ObjectIdentifier(download))
        ask(say("Not downloaded", "ফাইল নামেনি"), say("Check the internet and try again.", "ইন্টারনেট দেখে আবার চেষ্টা করুন।"), [Self.fine]) { _ in }
    }
}

/// WebKit keeps its listeners for good, so it is given this one and not the page view itself.
private final class Ears: NSObject, WKScriptMessageHandler {
    private weak var owner: WebController?
    init(_ owner: WebController) { self.owner = owner }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { owner?.hear(message) }
}
