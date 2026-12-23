import InfoKit
import SwiftUI
import WebKit

/// Hosts the shared portal view. Keep it in the window: WebKit throttles pages that aren't.
struct PortalHost: UIViewRepresentable {
  let client: PortalClient
  /// Only one host holds the view at a time.
  let isActive: Bool
  func makeUIView(context: Context) -> UIView { UIView() }
  func updateUIView(_ view: UIView, context: Context) {
    guard isActive, client.webView.superview !== view else { return }
    client.webView.frame = view.bounds
    client.webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.addSubview(client.webView)
  }
}

/// An INFO page shown as is, sharing the app's sign-in. The student drives any form on it.
@Observable final class PortalPage: NSObject, WKNavigationDelegate, WKUIDelegate {
  private(set) var title = ""
  private(set) var progress = 0.0
  private(set) var isLoading = false
  private(set) var canGoBack = false
  private(set) var error: PortalError?
  private(set) var url: URL?
  /// False until the page on screen has been read and isn't INFO's sign-in page.
  private(set) var hasContent = false
  @ObservationIgnored let webView: WKWebView
  @ObservationIgnored private weak var model: AppModel?
  @ObservationIgnored private var path = ""
  @ObservationIgnored private var renewed = false
  @ObservationIgnored private var check: Task<Void, Never>?
  @ObservationIgnored private var showsFormResult = false
  @ObservationIgnored private var watches: [NSKeyValueObservation] = []

  override init() {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .default()
    // INFO's pages have no mobile viewport. Give them one and keep wide tables scrollable.
    let fit = """
      if (!document.querySelector('meta[name=viewport]')) { const m = document.createElement('meta'); m.name = 'viewport'; m.content = 'width=device-width, initial-scale=1'; document.head.append(m); }
      const s = document.createElement('style'); s.textContent = 'body{overflow-x:auto} input,select,textarea{font-size:16px !important} img{max-width:100%;height:auto}'; document.head.append(s);
      document.querySelectorAll('form[target]').forEach(f => { if (!window.frames[f.target]) f.removeAttribute('target'); });
      """
    config.userContentController.addUserScript(WKUserScript(source: fit, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    webView = WKWebView(frame: .zero, configuration: config)
    super.init()
    webView.navigationDelegate = self
    webView.uiDelegate = self
    webView.allowsBackForwardNavigationGestures = true
    watches = [
      webView.observe(\.estimatedProgress) { [weak self] v, _ in MainActor.assumeIsolated { self?.progress = v.estimatedProgress } },
      webView.observe(\.canGoBack) { [weak self] v, _ in MainActor.assumeIsolated { self?.canGoBack = v.canGoBack } },
      webView.observe(\.title) { [weak self] v, _ in MainActor.assumeIsolated { self?.title = v.title ?? "" } },
      webView.observe(\.url) { [weak self] v, _ in MainActor.assumeIsolated { self?.url = v.url } },
    ]
  }

  /// `path` is relative to INFO, for example "/info/p3/POLLS.php?P3PROG=POLLS".
  func open(_ path: String, model: AppModel) async {
    self.path = path
    self.model = model
    error = nil
    isLoading = true
    do {
      try await model.ensureSession()
      webView.load(URLRequest(url: model.client.url(path)))
    } catch { isLoading = false; self.error = error as? PortalError ?? .offline }
  }

  func goBack() { webView.goBack() }

  /// Never sends a form a second time: after a submission this opens the page fresh instead.
  func reload() {
    if showsFormResult { openFresh() } else { webView.reload() }
  }

  /// The page on screen, or nil when its address isn't a link worth sharing.
  var shareURL: URL? { url.flatMap { ["http", "https"].contains($0.scheme) ? $0 : nil } }

  private func openFresh() {
    guard let model else { return }
    webView.load(URLRequest(url: model.client.url(path)))
  }

  private func isElsewhere(_ url: URL) -> Bool {
    guard ["http", "https"].contains(url.scheme?.lowercased()) else { return !["about", "blob", "data", "javascript"].contains(url.scheme?.lowercased() ?? "") }
    return url.host()?.lowercased() != model?.client.base.host()?.lowercased()
  }

  func webView(_: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
    if action.navigationType == .formResubmitted { openFresh(); return .cancel }
    if action.navigationType == .linkActivated, let url = action.request.url, isElsewhere(url) {
      await UIApplication.shared.open(url)
      return .cancel
    }
    if action.targetFrame?.isMainFrame == true { showsFormResult = (action.request.httpMethod ?? "GET").uppercased() != "GET" }
    return .allow
  }

  func webView(_: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
    guard response.isForMainFrame else { return .allow }
    if let http = response.response as? HTTPURLResponse, http.statusCode >= 400, http.value(forHTTPHeaderField: "cf-mitigated") == nil {
      isLoading = false
      error = .server(http.statusCode)
      return .cancel
    }
    return .allow
  }

  func webView(_: WKWebView, didStartProvisionalNavigation _: WKNavigation!) { isLoading = true; error = nil }
  func webView(_: WKWebView, didCommit _: WKNavigation!) { inspect() }
  func webView(_: WKWebView, didFinish _: WKNavigation!) { isLoading = false }
  func webView(_: WKWebView, didFail _: WKNavigation!, withError e: Error) { failed(e) }
  func webView(_: WKWebView, didFailProvisionalNavigation _: WKNavigation!, withError e: Error) { failed(e) }
  func webViewWebContentProcessDidTerminate(_: WKWebView) { openFresh() }

  /// Keeps each new page covered until its HTML is in. INFO sends signed-out students through a redirect to its
  /// sign-in form; instead of showing that, renew the session once and open the requested page again.
  private func inspect() {
    hasContent = false
    check?.cancel()
    check = Task {
      while !Task.isCancelled, await run("document.readyState") == "loading" { try? await Task.sleep(for: .milliseconds(80)) }
      let html = await run("document.documentElement.outerHTML") ?? ""
      guard !Task.isCancelled else { return }
      guard InfoParser.isSignedOut(html, url: webView.url) else { renewed = false; hasContent = true; return }
      webView.stopLoading()
      guard !renewed, let model else { isLoading = false; error = .signedOut; return }
      renewed = true
      await open(path, model: model)
    }
  }

  private func run(_ script: String) async -> String? { try? await webView.evaluateJavaScript(script) as? String }

  private func failed(_ e: Error) {
    let code = (e as NSError).code
    // Cancelled: another page replaced this one. 102: the app stopped it and already said why.
    if code == NSURLErrorCancelled { return }
    isLoading = false
    if code != 102 { error = code == NSURLErrorTimedOut ? .timedOut : .offline }
  }

  // Links that would open a new window load here instead.
  func webView(_ v: WKWebView, createWebViewWith _: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures _: WKWindowFeatures) -> WKWebView? {
    guard action.targetFrame == nil, let url = action.request.url else { return nil }
    if isElsewhere(url) { UIApplication.shared.open(url) } else { v.load(action.request) }
    return nil
  }

  // INFO's forms use alert() and confirm(); without these they silently do nothing.
  private(set) var dialog: Dialog?
  /// Closes the dialog. Safe to call more than once; only the first answer counts.
  func answer(_ ok: Bool) { let open = dialog; dialog = nil; open?.answer(ok) }
  struct Dialog: Identifiable { let id = UUID(); let message: String; let asks: Bool; let answer: (Bool) -> Void }
  func webView(_: WKWebView, runJavaScriptAlertPanelWithMessage m: String, initiatedByFrame _: WKFrameInfo) async {
    _ = await withCheckedContinuation { c in dialog = Dialog(message: m, asks: false) { c.resume(returning: $0) } }
  }
  func webView(_: WKWebView, runJavaScriptConfirmPanelWithMessage m: String, initiatedByFrame _: WKFrameInfo) async -> Bool {
    let ok = await withCheckedContinuation { c in dialog = Dialog(message: m, asks: true) { c.resume(returning: $0) } }
    return ok
  }
}

struct PortalPageView: UIViewRepresentable {
  let page: PortalPage
  func makeUIView(context: Context) -> WKWebView { page.webView }
  func updateUIView(_: WKWebView, context: Context) {}
}
