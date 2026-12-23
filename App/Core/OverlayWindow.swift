import SwiftUI

/// Shows content in its own window, above everything the app presents, sheets included.
/// The screens underneath stay as they are, so work in progress isn't lost.
struct OverlayWindow<Content: View>: UIViewRepresentable {
  let isShown: Bool
  let level: UIWindow.Level
  @ViewBuilder let content: Content

  func makeUIView(context: Context) -> OverlayAnchor { OverlayAnchor() }
  func updateUIView(_ view: OverlayAnchor, context: Context) {
    view.level = level
    view.content = isShown ? AnyView(content.environment(\.scenePhase, context.environment.scenePhase).tint(.brand)) : nil
  }
  static func dismantleUIView(_ view: OverlayAnchor, coordinator: ()) { view.content = nil }
}

final class OverlayAnchor: UIView {
  var level = UIWindow.Level.normal
  private var overlay: UIWindow?
  var content: AnyView? { didSet { update() } }

  override func didMoveToWindow() { super.didMoveToWindow(); update() }

  private func update() {
    guard let content, let window, let scene = window.windowScene else {
      overlay?.isHidden = true
      overlay = nil
      return
    }
    if let host = overlay?.rootViewController as? UIHostingController<AnyView> { host.rootView = content; return }
    scene.windows.forEach { $0.endEditing(true) }
    let overlay = UIWindow(windowScene: scene)
    overlay.windowLevel = level
    overlay.rootViewController = UIHostingController(rootView: content)
    overlay.isHidden = false
    self.overlay = overlay
  }
}
