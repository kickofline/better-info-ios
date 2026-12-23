import InfoKit
import SwiftUI

struct PortalWebView: View {
  let title: String
  let path: String
  @Environment(AppModel.self) private var model
  @Environment(\.openURL) private var openURL
  @AppStorage("formNotesSeen") private var notesSeen = ""
  @State private var page: PortalPage?
  @State private var showsNote = false

  var body: some View {
    ZStack {
      Color(.systemBackground).ignoresSafeArea()
      if let page {
        PortalPageView(page: page)
          .ignoresSafeArea(edges: .bottom)
          .opacity(page.hasContent && page.error == nil ? 1 : 0)
          .accessibilityHidden(!page.hasContent || page.error != nil)
        if page.error != nil || !page.hasContent {
          LoadingOrError(isLoading: page.isLoading, error: page.error) { await page.open(path, model: model) }
        }
      }
    }
    .safeAreaInset(edge: .top, spacing: 0) { header }
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.hidden, for: .tabBar)
    .toolbar { controls }
    .alert("INFO says", isPresented: dialogShown, presenting: page?.dialog) { dialog in
      if dialog.asks { Button("Cancel", role: .cancel) { page?.answer(false) } }
      Button("OK") { page?.answer(true) }
    } message: { Text($0.message) }
    .task {
      guard page == nil else { return }
      noteIfNeeded()
      let fresh = PortalPage()
      page = fresh
      await fresh.open(path, model: model)
    }
  }

  private var dialogShown: Binding<Bool> {
    Binding { page?.dialog != nil } set: { if !$0 { page?.answer(false) } }
  }

  private var shareURL: URL { page?.shareURL ?? model.client.url(path) }

  private var header: some View {
    VStack(spacing: 0) {
      if let page, page.isLoading, page.hasContent {
        ProgressView(value: page.progress).accessibilityLabel("Loading")
      }
      if showsNote {
        HStack(alignment: .firstTextBaseline) {
          Text("Anything you submit here goes to OBU.").frame(maxWidth: .infinity, alignment: .leading)
          Button("Dismiss", systemImage: "xmark") { withAnimation { showsNote = false } }.labelStyle(.iconOnly).buttonStyle(.borderless)
        }
        .font(.footnote)
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
      }
    }
  }

  @ToolbarContentBuilder private var controls: some ToolbarContent {
    ToolbarItemGroup(placement: .bottomBar) {
      Button("Previous Page", systemImage: "chevron.backward") { page?.goBack() }.disabled(page?.canGoBack != true)
      Spacer()
      Button("Reload", systemImage: "arrow.clockwise") { page?.reload() }.disabled(page?.hasContent != true || page?.isLoading == true)
      Spacer()
      ShareLink(item: shareURL)
      Spacer()
      Button("Open in Safari", systemImage: "safari") { openURL(shareURL) }
    }
  }

  private func noteIfNeeded() {
    guard PageInfo.find(path)?.sendsForms == true else { return }
    let key = PageInfo.key(path)
    let seen = notesSeen.split(separator: "\n").map(String.init)
    guard !seen.contains(key) else { return }
    showsNote = true
    notesSeen = (seen + [key]).joined(separator: "\n")
  }
}
