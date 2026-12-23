import SwiftUI

@main struct BetterInfoApp: App {
  @State private var model: AppModel
  @State private var lock = AppLock()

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
  }
}
