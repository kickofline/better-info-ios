import SwiftUI
import UserNotifications

@main struct BetterInfoApp: App {
  @State private var model: AppModel
  @State private var lock = AppLock()
  @Environment(\.scenePhase) private var scenePhase

  init() {
    var base = PortalClient.liveBase
    #if DEBUG
    // Development builds talk to the local mock unless told otherwise.
    base = URL(string: "http://localhost:4173")!
    let defaults = UserDefaults.standard  // launch arguments: -mock <url>, or -live YES
    if let mock = defaults.string(forKey: "mock").flatMap(URL.init(string:)) { base = mock }
    if defaults.bool(forKey: "live") { base = PortalClient.liveBase }
    #endif
    _model = State(initialValue: AppModel(client: PortalClient(base: base)))
    UNUserNotificationCenter.current().delegate = NotificationTaps.shared
  }

  var body: some Scene {
    WindowGroup {
      RootView().environment(model).environment(lock)
        #if DEBUG
        // Signs in from the launch environment so simulator runs can skip typing.
        .task {
          let env = ProcessInfo.processInfo.environment
          if model.phase == .signedOut, let user = env["INFO_USER"], let pass = env["INFO_PASS"] {
            await model.signIn(username: user, password: pass, remember: true)
          }
        }
        #endif
    }
    .onChange(of: scenePhase, initial: true) {
      if scenePhase != .background { wake() } else { BackgroundRefresh.schedule(for: model) }
    }
    .backgroundTask(.appRefresh(BackgroundRefresh.id)) { await refresh() }
  }

  /// iOS can start the app while the phone is locked, for a widget button or a background refresh. Nothing saved can be read
  /// then, so it all has to be read again.
  private func wake() { if model.isAsleep { model = AppModel(client: model.client) } }

  private func refresh() async {
    wake()
    await BackgroundRefresh.run(model)
  }
}
