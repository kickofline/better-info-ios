import SwiftUI

struct RootView: View {
  @Environment(AppModel.self) private var model
  @Environment(AppLock.self) private var lock
  @Environment(\.scenePhase) private var scenePhase
  @State private var navigator = Navigator()

  var body: some View {
    ZStack {
      // WebKit slows pages down when they aren't in a window, so the hidden page sits behind everything.
      PortalHost(client: model.client, isActive: !model.showsBrowserCheck).allowsHitTesting(false).accessibilityHidden(true)
      Group {
        switch model.phase {
        case .signedOut: SignInView()
        case .ready: tabs
        }
      }
      .background(Color(.systemBackground))
    }
    .background(OverlayWindow(isShown: model.showsBrowserCheck, level: .normal + 1) { BrowserCheck(client: model.client) })
    .background(OverlayWindow(isShown: lock.isLocked || (lock.isEnabled && scenePhase != .active), level: .alert + 1) { LockView().environment(lock) })
    .environment(navigator)
    .tint(.brand)
    .onChange(of: scenePhase) { if scenePhase == .background { lock.lock() } }
  }

  private var tabs: some View {
    @Bindable var navigator = navigator
    return TabView(selection: $navigator.tab) {
      Tab("Today", systemImage: "sun.max", value: AppTab.today) { NavigationStack { TodayView().infoDestinations() } }
      Tab("Schedule", systemImage: "calendar", value: AppTab.schedule) { NavigationStack { ScheduleView().infoDestinations() } }
      Tab("Hours", systemImage: "clock", value: AppTab.hours) { NavigationStack { WorkStudyView().infoDestinations() } }
      Tab("Courses", systemImage: "books.vertical", value: AppTab.courses) { NavigationStack { CoursesView().infoDestinations() } }
      Tab("More", systemImage: "ellipsis", value: AppTab.more) { NavigationStack { MoreView().infoDestinations() } }
    }
    .sheet(isPresented: $navigator.isLoggingHours) { LogHoursView() }
  }
}

/// INFO's own connection check, shown only when it needs the student.
private struct BrowserCheck: View {
  let client: PortalClient
  var body: some View {
    PortalHost(client: client, isActive: true)
      .safeAreaInset(edge: .top) {
        Text("INFO is checking your connection. Finish the check to continue.")
          .font(.subheadline).frame(maxWidth: .infinity).padding().background(.bar)
      }
      .background(Color(.systemBackground))
  }
}
