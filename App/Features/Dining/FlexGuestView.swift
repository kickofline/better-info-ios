import SwiftUI
import WebKit

/// Flex Bucks' own site, where the student shares their account with stu.exposed. The app opens the guest form and fills in the
/// address. The student signs in and taps ADD.
struct FlexGuestView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @State private var page: FlexGuestPage?

  static func address(for store: DiningStore) -> URL {
    #if DEBUG
    if store.base != DiningStore.live { return store.base.appending(path: "guestaccess.php") }
    #endif
    return URL(string: "https://connectobu.atriumcampus.com/guestaccess.php")!
  }

  var body: some View {
    NavigationStack {
      Group { if let page { FlexGuestWeb(page: page).ignoresSafeArea(edges: .bottom) } else { Color.clear } }
        .overlay { if page?.isLoading == true { ProgressView() } }
        .safeAreaInset(edge: .bottom) { steps }
        .navigationTitle("Flex Bucks")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
    }
    .interactiveDismissDisabled()
    .task {
      guard let email = model.dining.guestEmail else { return dismiss() }
      if page == nil { page = FlexGuestPage(email: email, address: Self.address(for: model.dining)) }
      while !Task.isCancelled, model.dining.guestEmail != nil {
        try? await Task.sleep(for: .seconds(4))
        await model.dining.checkInvite()
      }
      if !Task.isCancelled { dismiss() }
    }
  }

  private var steps: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(page?.isFilledIn == true ? "Tap ADD at the bottom."
        : page?.isSignedIn == true ? "Tap ADD, paste this address, then tap ADD again."
        : "Sign in with your OBU account.")
        .font(.subheadline)
      if let email = model.dining.guestEmail, page?.isSignedIn == true {
        HStack {
          Text(email).font(.footnote.monospaced()).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
          Spacer(minLength: 8)
          CopyButton(value: email).buttonStyle(.bordered).controlSize(.small)
        }
      } else if let email = model.dining.guestEmail {
        Button("Copy the address and use Safari") {
          UIPasteboard.general.string = email
          openURL(Self.address(for: model.dining))
        }
        .font(.footnote)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding()
    .background(.bar)
  }
}

@Observable final class FlexGuestPage: NSObject, WKNavigationDelegate, WKUIDelegate {
  private(set) var isLoading = true
  private(set) var isSignedIn = false
  private(set) var isFilledIn = false
  @ObservationIgnored let webView: WKWebView
  @ObservationIgnored private let email: String
  @ObservationIgnored private let address: URL
  @ObservationIgnored private var openedForm = false

  init(email: String, address: URL) {
    self.email = email
    self.address = address
    // Nothing from this sign-in stays on the phone.
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    webView = WKWebView(frame: .zero, configuration: config)
    super.init()
    webView.navigationDelegate = self
    webView.uiDelegate = self
    webView.load(URLRequest(url: address))
  }

  func webView(_: WKWebView, didStartProvisionalNavigation _: WKNavigation!) { isLoading = true }
  func webView(_: WKWebView, didFail _: WKNavigation!, withError _: Error) { isLoading = false }
  func webView(_: WKWebView, didFailProvisionalNavigation _: WKNavigation!, withError _: Error) { isLoading = false }
  func webView(_: WKWebView, didFinish _: WKNavigation!) {
    isLoading = false
    isSignedIn = webView.url?.host() == address.host() && webView.url?.path().contains("login") == false
    if isSignedIn { Task { await help() } } else { isFilledIn = false }
  }
  func webView(_ v: WKWebView, createWebViewWith _: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures _: WKWindowFeatures) -> WKWebView? {
    if action.targetFrame == nil { v.load(action.request) }
    return nil
  }

  /// Fills in the address on the guest form, or opens that form once. Never submits it.
  private func help() async {
    let js = """
      const visible = e => e.offsetParent !== null;
      if (document.querySelector('input[type=password]')) return 'none';
      const label = e => [e.name, e.id, e.placeholder, e.getAttribute('aria-label'), ...[...(e.labels || [])].map(l => l.textContent)].join(' ');
      const field = [...document.querySelectorAll('input')].find(e => visible(e) && ['email', 'text', ''].includes(e.type) && (e.type === 'email' || /e-?mail/i.test(label(e))));
      if (field) {
        if (!field.value) {
          field.value = email;
          for (const kind of ['input', 'change']) field.dispatchEvent(new Event(kind, { bubbles: true }));
        }
        field.scrollIntoView({ block: 'center' });
        return field.value === email ? 'filled' : 'none';
      }
      if (!mayOpen || !/guestaccess/i.test(location.pathname)) return 'none';
      const text = e => (e.value || e.textContent || '').trim();
      const add = [...document.querySelectorAll('a, button, input[type=button], input[type=submit]')].filter(e => visible(e) && /^add$/i.test(text(e)));
      if (add.length !== 1) return 'none';
      add[0].click();
      return 'opened';
      """
    for _ in 0..<4 {
      let result = try? await webView.callAsyncJavaScript(js, arguments: ["email": email, "mayOpen": !openedForm], contentWorld: .defaultClient) as? String
      if result == "filled" { isFilledIn = true; return }
      if result == "opened" { openedForm = true }
      try? await Task.sleep(for: .milliseconds(600))
    }
  }
}

private struct FlexGuestWeb: UIViewRepresentable {
  let page: FlexGuestPage
  func makeUIView(context: Context) -> WKWebView { page.webView }
  func updateUIView(_: WKWebView, context: Context) {}
}
