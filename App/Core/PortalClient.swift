import InfoKit
import Observation
import UIKit
import WebKit

enum PortalError: LocalizedError, Equatable {
  case offline, timedOut, signedOut, blocked, needsBrowserCheck
  case badCredentials(String?)
  case server(Int)
  case unreadable
  case signInUnfinished

  var errorDescription: String? {
    switch self {
    case .offline: "You're offline. Connect to the internet and try again."
    case .timedOut: "INFO took too long to answer. Try again."
    case .signedOut: "Your INFO session ended. Sign in again."
    case .blocked: "The app stopped a request it wasn't expecting."
    case .needsBrowserCheck: "INFO wants to check your connection first."
    case .badCredentials(let text): text ?? "INFO didn't accept that username and password."
    case .server(let code): "INFO had a problem (error \(code)). Try again later."
    case .unreadable: "INFO changed this page and the app can't read it yet. You can still open it on INFO."
    case .signInUnfinished: "INFO didn't finish signing you in. Try again in a moment."
    }
  }
}

struct PortalResponse: Sendable { var html: String; var url: URL }

/// Every request goes through one WebKit view, because INFO sits behind a browser check that URLSession can't pass.
/// Automatic requests are limited to `RequestPolicy`. Changes only happen through `submitWorkStudy`.
final class PortalClient: NSObject {
  static let liveBase = URL(string: "https://info.obu.edu")!
  let base: URL
  let webView: WKWebView
  /// Set while INFO shows a browser check that needs the student. The app presents `webView`.
  var onBrowserCheck: ((Bool) -> Void)?
  /// Goes up when the student signs out. Work that started under an older number must stop.
  private(set) var session = 0
  private var navigation: CheckedContinuation<Void, Error>?
  private var navigationID = 0
  /// The page load WebKit most recently started, so a late callback from an earlier one is ignored.
  private var tracked: WKNavigation?
  private var crashes = 0
  private var writes = 0
  private var originReady = false
  private var opening: Task<Void, Error>?

  init(base: URL = PortalClient.liveBase) {
    self.base = base
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .default()
    webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 700), configuration: config)
    super.init()
    webView.navigationDelegate = self
  }

  func url(_ path: String) -> URL {
    URL(string: path, relativeTo: base.appending(path: "info/p3/"))?.absoluteURL ?? base
  }

  // MARK: Reading

  func get(_ path: String) async throws -> PortalResponse {
    let target = url(path)
    guard RequestPolicy.allowsAutomaticGet(target) else { throw PortalError.blocked }
    return try await fetch(target, method: "GET", body: nil)
  }

  /// The public course search. It filters a list and changes nothing on the student's record.
  func searchCourses(fields: [FormField]) async throws -> PortalResponse {
    guard fields.first(where: { $0.name == "task" })?.value == "filter" else { throw PortalError.blocked }
    return try await fetch(url("CLASSSCHED.php"), method: "POST", body: Self.encode(fields))
  }

  // MARK: Changing

  /// Sends a work-study form the student just confirmed. Never retried automatically.
  func submitWorkStudy(action: String, fields: [FormField]) async throws -> PortalResponse {
    let target = url(action)
    let names = Set(fields.map(\.name))
    guard target.host() == base.host(), target.path().lowercased() == "/info/p3/ws_stuhours.php",
      names.isSuperset(of: ["task", "mode"]), fields.first(where: { $0.name == "task" })?.value == "endmanage"
    else { throw PortalError.blocked }
    writes += 1
    defer { writes -= 1 }
    return try await fetch(target, method: "POST", body: Self.encode(fields))
  }

  // MARK: Session

  func check(_ started: Int) throws { if started != session { throw PortalError.signedOut } }

  /// Fills in and submits INFO's own sign-in form. Returns only once the student's own menu has loaded.
  func signIn(username: String, password: String) async throws {
    let mine = session
    try await load(url("landingpage.php"))
    let page = try await currentHTML()
    if !InfoParser.isLoginPage(page) {
      // An earlier session is still open. Close it so the right student is signed in.
      await purge()
      try check(mine)
      try await load(url("landingpage.php"))
      guard InfoParser.isLoginPage(try await currentHTML()) else { throw PortalError.unreadable }
    }
    try check(mine)
    // The password only goes to INFO's own sign-in address, as a POST, in this page.
    let js = """
      const f = document.querySelector('input[name="PASSWD" i]')?.form;
      const u = f?.querySelector('input[name="USERID" i]'), p = f?.querySelector('input[name="PASSWD" i]');
      if (!u || !p) return false;
      const to = new URL(f.getAttribute('action') || '', document.baseURI);
      if (location.origin !== origin || to.origin !== origin || to.pathname.toLowerCase() !== '/info/p3/p3login.php') return false;
      if ((f.getAttribute('method') || '').toLowerCase() !== 'post') return false;
      if (!['', '_self', '_top', '_parent'].includes((f.getAttribute('target') || '').toLowerCase())) return false;
      u.value = user; p.value = pass;
      setTimeout(() => HTMLFormElement.prototype.submit.call(f), 0);
      return true;
      """
    try await navigate {
      let ok = try await self.webView.callAsyncJavaScript(js, arguments: ["user": username, "pass": password, "origin": Self.origin(of: self.base)], contentWorld: .defaultClient) as? Bool
      guard ok == true else { throw PortalError.unreadable }
    }
    try await settle()
    var html = try await currentHTML()
    if InfoParser.isLoginPage(html) { throw PortalError.badCredentials(InfoParser.loginMessage(html)) }
    if !Self.isMenu(html) {
      // An error or an unfamiliar page proves nothing, so ask for the menu, which only a signed-in student gets.
      try await load(url("P4LMENU.php"))
      html = try await currentHTML()
    }
    try check(mine)
    guard Self.isMenu(html) else { throw PortalError.signInUnfinished }
  }

  private static func isMenu(_ html: String) -> Bool { (try? InfoParser.menu(html))?.items.isEmpty == false }

  private static func origin(of url: URL) -> String {
    "\(url.scheme ?? "https")://\(url.host() ?? "")" + (url.port.map { ":\($0)" } ?? "")
  }

  /// Stops everything that belongs to the current session, right away. A change already on its way to INFO is left to finish.
  func invalidate() {
    session += 1
    originReady = false
    opening?.cancel(); opening = nil
    finish(.failure(PortalError.signedOut))
    if writes == 0 { webView.stopLoading() }
  }

  func signOut() async {
    invalidate()
    while writes > 0 { try? await Task.sleep(for: .milliseconds(40)) }
    await purge()
  }

  /// Closes the page, then removes what WebKit stored for it.
  private func purge() async {
    try? await navigate { self.webView.loadHTMLString("", baseURL: nil) }
    originReady = false
    let store = webView.configuration.websiteDataStore
    await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes().subtracting([WKWebsiteDataTypeCookies]), modifiedSince: .distantPast)
    // Keep Cloudflare's clearance so signing back in doesn't trigger another browser check.
    for cookie in await store.httpCookieStore.allCookies() where !cookie.name.hasPrefix("cf_") && !cookie.name.hasPrefix("__cf") {
      await store.httpCookieStore.deleteCookie(cookie)
    }
  }

  // MARK: Plumbing

  static func encode(_ fields: [FormField]) -> String {
    var allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._*")
    allowed.insert(" ")
    func esc(_ s: String) -> String { (s.addingPercentEncoding(withAllowedCharacters: allowed) ?? "").replacingOccurrences(of: " ", with: "+") }
    return fields.map { esc($0.name) + "=" + esc($0.value) }.joined(separator: "&")
  }

  private func fetch(_ url: URL, method: String, body: String?, isRetry: Bool = false) async throws -> PortalResponse {
    let mine = session
    try await openOrigin()
    try check(mine)
    let js = """
      const c = new AbortController(); const t = setTimeout(() => c.abort(), 25000);
      try {
        const o = { method, credentials: 'same-origin', cache: 'no-store', signal: c.signal };
        if (body !== null) { o.body = body; o.headers = { 'Content-Type': 'application/x-www-form-urlencoded' }; }
        const r = await fetch(url, o);
        return { status: r.status, url: r.url, check: r.headers.get('cf-mitigated') || '', html: await r.text() };
      } catch (e) { return { status: 0, url: '', check: '', html: e.name || '' }; }
      finally { clearTimeout(t); }
      """
    let raw: Any?
    do {
      raw = try await webView.callAsyncJavaScript(js, arguments: ["url": url.absoluteString, "method": method, "body": body ?? NSNull()], contentWorld: .defaultClient)
    } catch {
      try check(mine)
      // iOS may have stopped the page while the app was in the background. Reads are safe to repeat, changes are not.
      originReady = false
      if method == "GET", !isRetry { return try await fetch(url, method: method, body: body, isRetry: true) }
      throw PortalError.offline
    }
    guard let r = raw as? [String: Any], let status = r["status"] as? Int, let html = r["html"] as? String else { throw PortalError.unreadable }
    if status == 0, method == "GET" { try check(mine) }
    if status == 0 { throw html == "AbortError" ? PortalError.timedOut : .offline }
    if r["check"] as? String == "challenge" {
      // Loading a page again runs the check. INFO never saw this request, but a change is still left for the student to repeat.
      originReady = false
      if method == "GET", !isRetry { return try await fetch(url, method: method, body: body, isRetry: true) }
      throw PortalError.needsBrowserCheck
    }
    guard (200..<300).contains(status) else { throw PortalError.server(status) }
    let final = (r["url"] as? String).flatMap(URL.init(string:)) ?? url
    if InfoParser.isSignedOut(html, url: final) { throw PortalError.signedOut }
    return PortalResponse(html: html, url: final)
  }

  /// Requests run from a page on INFO itself. Callers that arrive together share one page load.
  private func openOrigin() async throws {
    if originReady { return }
    if let opening { return try await opening.value }
    let task = Task { try await load(url("landingpage.php")) }
    opening = task
    defer { if opening == task { opening = nil } }
    try await task.value
  }

  private func currentHTML() async throws -> String {
    try await webView.callAsyncJavaScript("return document.documentElement.outerHTML", contentWorld: .defaultClient) as? String ?? ""
  }

  /// Loads a page and waits out Cloudflare's browser check, showing it to the student if it doesn't clear by itself.
  private func load(_ url: URL) async throws {
    try await navigate { self.webView.load(URLRequest(url: url, timeoutInterval: 25)) }
    try await settle()
  }

  private func settle() async throws {
    let mine = session, crashed = crashes
    var shown = false
    defer { if shown { onBrowserCheck?(false) } }
    for tick in 0..<240 {
      try check(mine)
      if crashes != crashed { throw PortalError.offline }
      let title = try? await webView.callAsyncJavaScript("return document.querySelector('script[src*=\"challenge-platform/h/\"]') && !document.forms.length ? 'check' : document.title", contentWorld: .defaultClient) as? String ?? "check"
      try check(mine)
      if let title, title != "check" && !title.hasPrefix("Just a moment") { originReady = true; return }
      if tick == 8 { shown = true; onBrowserCheck?(true) }
      try await Task.sleep(for: .milliseconds(500))
    }
    throw PortalError.needsBrowserCheck
  }

  private func navigate(_ start: @escaping () async throws -> Void) async throws {
    finish(.failure(CancellationError()))
    navigationID += 1
    tracked = nil
    let id = navigationID
    let timeout = Task { [weak self] in
      try await Task.sleep(for: .seconds(30))
      guard let self, id == navigationID, navigation != nil else { return }
      webView.stopLoading()
      finish(.failure(PortalError.timedOut))
    }
    defer { timeout.cancel() }
    try await withCheckedThrowingContinuation { c in
      navigation = c
      Task {
        guard id == self.navigationID, self.navigation != nil else { return }
        do { try await start() } catch { if id == self.navigationID { self.finish(.failure(error)) } }
      }
    }
  }

  private func finish(_ result: Result<Void, Error>) {
    guard let c = navigation else { return }
    navigation = nil
    c.resume(with: result)
  }
}

extension PortalClient: WKNavigationDelegate {
  /// This view never leaves INFO. Frames inside a page may, because the browser check uses one.
  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
    guard action.targetFrame?.isMainFrame != false, let url = action.request.url, url.scheme != "about" else { return .allow }
    return Self.origin(of: url).lowercased() == Self.origin(of: base).lowercased() ? .allow : .cancel
  }

  func webView(_ webView: WKWebView, didStartProvisionalNavigation started: WKNavigation!) { tracked = started }
  func webView(_ webView: WKWebView, didFinish done: WKNavigation!) { if done === tracked { finish(.success(())) } }
  func webView(_ webView: WKWebView, didFail failed: WKNavigation!, withError error: Error) { fail(failed, error) }
  func webView(_ webView: WKWebView, didFailProvisionalNavigation failed: WKNavigation!, withError error: Error) { fail(failed, error) }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { crashes += 1; originReady = false; finish(.failure(PortalError.offline)) }

  private func fail(_ failed: WKNavigation?, _ error: Error) {
    guard failed === tracked else { return }
    let e = error as NSError
    if e.domain == NSURLErrorDomain, e.code == NSURLErrorCancelled { return }  // replaced by a redirect
    originReady = false
    finish(.failure(e.code == NSURLErrorTimedOut ? PortalError.timedOut : .offline))
  }
}
