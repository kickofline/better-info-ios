import InfoKit
import SwiftUI

/// Covers the app while it is locked, and hides it in the app switcher.
struct LockView: View {
  @Environment(AppLock.self) private var lock
  @Environment(\.scenePhase) private var scenePhase
  /// Closing the Face ID prompt makes the scene active again. Without this it would ask in a loop.
  @State private var hasAsked = false

  var body: some View {
    ZStack {
      Color(.systemBackground).ignoresSafeArea()
      VStack(spacing: 16) {
        Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(.tint).accessibilityHidden(true)
        Text("Better INFO").font(.title2.bold())
        if lock.isLocked {
          Button("Unlock") { Task { await lock.unlock() } }
            .buttonStyle(.brandProminent)
            .controlSize(.large)
        }
      }
      .padding()
    }
    .accessibilityAddTraits(.isModal)
    .onAppear(perform: ask)
    .onChange(of: scenePhase) {
      if scenePhase == .background { hasAsked = false }
      ask()
    }
  }

  private func ask() {
    guard scenePhase == .active, lock.isLocked, !hasAsked else { return }
    hasAsked = true
    Task { await lock.unlock() }
  }
}
