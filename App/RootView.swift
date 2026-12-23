import InfoKit
import SwiftUI
import WidgetKit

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
        case .signedOut: if !model.isAsleep { SignInView() }
        case .ready: tabs
        }
      }
      .background(Color(.systemBackground))
    }
    .background(OverlayWindow(isShown: model.showsBrowserCheck, level: .normal + 1) { BrowserCheck(client: model.client) })
    .background(OverlayWindow(isShown: lock.isLocked || (lock.isEnabled && scenePhase != .active), level: .alert + 1) { LockView().environment(lock) })
    .environment(navigator)
    .tint(.brand)
    .onChange(of: scenePhase) {
      if scenePhase == .background { lock.lock() }
      if scenePhase == .active {
        ShiftClock.shared.reload(); follow()
        Task { await Alerts.shared.checkPermission(); await Alerts.shared.sync(); await model.checkGrades() }
      }
    }
    .onChange(of: Inbox.shared.destination) { follow() }
    .onChange(of: model.phase) { follow() }
    .onOpenURL { Inbox.shared.destination = Destination(url: $0) }
    .onChange(of: snapshot, initial: true) { publish() }
    .onChange(of: DaysOff.shared.days) { WidgetCenter.shared.reloadAllTimelines(); Task { await Alerts.shared.sync() } }
    .onChange(of: automaticTabs, initial: true) { navigator.automatic = automaticTabs }
    .onChange(of: navigator.chosen) { if navigator.tab.route != nil, !navigator.chosen.contains(navigator.tab) { navigator.tab = .today } }
  }

  /// Goes where a widget, control or notification asked, once someone is signed in.
  private func follow() {
    guard model.phase == .ready, scenePhase == .active, let destination = Inbox.shared.destination else { return }
    Inbox.shared.destination = nil
    if destination == .shift, let shift = ShiftClock.shared.current, model.workStudy.isUnverified(shift) { return navigator.open(.hours) }
    navigator.open(destination)
  }

  /// Hours only for students with a work-study job, and Dining once it's connected.
  private var automaticTabs: [AppTab] {
    let isWorking = model.workStudy.isOffered
    return [.schedule] + (isWorking ? [.hours] : []) + [model.dining.hasTab ? .dining : .courses] + (isWorking ? [] : [.grades])
  }

  private var snapshot: Snapshot {
    guard model.phase == .ready else { return Snapshot() }
    let totals = model.workStudy.page.value?.totals
    return Snapshot(schedules: model.schedule.value ?? [], unpaidHours: totals?.unpaidHours, hoursLeft: totals?.hoursLeft)
  }

  private func publish() {
    if model.isAsleep { return }  // not signed out, only unreadable
    if model.phase == .ready {
      var fresh = snapshot
      // Not read yet isn't the same as no classes: that would end the countdowns.
      if model.schedule.value == nil { fresh.schedules = SharedStore.load(.snapshot, as: Snapshot.self)?.schedules ?? [] }
      SharedStore.save(fresh, .snapshot)
    } else { SharedStore.delete(.snapshot) }
    WidgetCenter.shared.reloadAllTimelines()
    Task { await Alerts.shared.sync() }
  }

  private var tabs: some View {
    @Bindable var navigator = navigator
    return TabView(selection: $navigator.tab) {
      Tab("Today", systemImage: AppTab.today.icon, value: AppTab.today) { NavigationStack { TodayView().infoDestinations() } }
      ForEach(navigator.chosen, id: \.self) { tab in
        Tab(tab.title, systemImage: tab.icon, value: tab) { NavigationStack { if let route = tab.route { RouteView(route: route).infoDestinations() } } }
      }
      Tab("More", systemImage: "ellipsis", value: AppTab.more) { NavigationStack(path: $navigator.morePath) { MoreView().infoDestinations() } }
    }
    .sheet(isPresented: $navigator.isLoggingHours) { LogHoursView() }
    .sheet(isPresented: $navigator.isLoggingShift) { LogHoursView(shift: ShiftClock.shared.current) }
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
