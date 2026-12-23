import ActivityKit
import AppIntents
import InfoKit
import SwiftUI
import UserNotifications
import WidgetKit

/// A work-study shift timed on this phone. Nothing here talks to INFO: ending a shift only fills in the
/// Log Hours form, which the student still has to confirm.
nonisolated struct Shift: Codable, Hashable, Sendable {
  var start: Date
  var end: Date?

  /// Whole quarter hours, at least one.
  static func rounded(_ seconds: TimeInterval) -> Double { max(0.25, (seconds / 900).rounded() / 4) }
}

nonisolated struct ShiftAttributes: ActivityAttributes {
  typealias ContentState = Shift
}

/// Starts and ends the shift, and keeps its Live Activity, reminder and widgets in step.
@Observable final class ShiftClock {
  static let shared = ShiftClock()
  private(set) var current: Shift?
  private static let reminder = "shift-reminder"
  /// Long enough that most shifts end first.
  private static let remindAfter: TimeInterval = 4 * 3600

  private init() { current = SharedStore.load(.shift, as: Shift.self) }

  var isRunning: Bool { current != nil && current?.end == nil }

  func reload() { current = SharedStore.load(.shift, as: Shift.self) }

  func start(at date: Date = .now) async {
    reload()
    // An ended shift still has hours to add, so it isn't replaced.
    guard current == nil else { return refreshWidgets() }
    let shift = Shift(start: date)
    save(shift)
    for old in Activity<ShiftAttributes>.activities { await old.end(nil, dismissalPolicy: .immediate) }
    if ActivityAuthorizationInfo().areActivitiesEnabled {
      _ = try? Activity.request(attributes: ShiftAttributes(), content: .init(state: shift, staleDate: nil))
    }
    await remind()
  }

  func end(at date: Date = .now) async {
    reload()
    guard var shift = current, shift.end == nil else { return }
    shift.end = max(date, shift.start)
    save(shift)
    UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.reminder])
    for activity in Activity<ShiftAttributes>.activities { await activity.update(.init(state: shift, staleDate: nil)) }
  }

  /// After the hours are on INFO, or the student discards the shift.
  func clear() async {
    current = nil
    SharedStore.delete(.shift)
    refreshWidgets()
    UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.reminder])
    for activity in Activity<ShiftAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
  }

  private func save(_ shift: Shift) {
    current = shift
    SharedStore.save(shift, .shift)
    refreshWidgets()
  }

  private func refreshWidgets() {
    WidgetCenter.shared.reloadAllTimelines()
    ControlCenter.shared.reloadAllControls()
  }

  /// Schedules the reminder to end the shift, if the student allows notifications.
  func remind() async {
    guard isRunning, let start = current?.start else { return }
    let center = UNUserNotificationCenter.current()
    guard (await center.notificationSettings()).authorizationStatus == .authorized else { return }
    let content = UNMutableNotificationContent()
    content.title = "Still on shift?"
    content.body = "You started at \(start.formatted(date: .omitted, time: .shortened)). End your shift when you're done."
    content.sound = .default
    content.userInfo = ["open": Destination.shift.rawValue]
    try? await center.add(UNNotificationRequest(identifier: Self.reminder, content: content,
      trigger: UNTimeIntervalNotificationTrigger(timeInterval: Self.remindAfter, repeats: false)))
  }
}

// MARK: Buttons outside the app. These run in the app's process.

struct StartShiftIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Start Shift"
  static let description = IntentDescription("Starts timing a work-study shift.")
  @MainActor func perform() async throws -> some IntentResult { await ShiftClock.shared.start(); return .result() }
}

struct EndShiftIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "End Shift"
  static let description = IntentDescription("Stops the shift. You add the hours to INFO in the app.")
  @MainActor func perform() async throws -> some IntentResult { await ShiftClock.shared.end(); return .result() }
}

/// The Control Center switch.
struct SetShiftIntent: SetValueIntent, LiveActivityIntent {
  static let title: LocalizedStringResource = "Start or End Shift"
  static let isDiscoverable = false
  @Parameter(title: "On shift") var value: Bool
  @MainActor func perform() async throws -> some IntentResult {
    if value { await ShiftClock.shared.start() } else { await ShiftClock.shared.end() }
    return .result()
  }
}

/// Places a widget, control or link can open.
nonisolated enum Destination: String, AppEnum, CaseIterable {
  case today, schedule, hours, logHours = "log", shift, poBox = "pobox", dining, grades
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Screen"
  static let caseDisplayRepresentations: [Destination: DisplayRepresentation] = [
    .today: "Today", .schedule: "Schedule", .hours: "Hours", .logHours: "Log Hours", .shift: "Shift", .poBox: "PO Box", .dining: "Dining", .grades: "Grades",
  ]
  var url: URL { URL(string: "betterinfo://\(rawValue)")! }
  init?(url: URL) {
    guard url.scheme == "betterinfo", let host = url.host() else { return nil }
    self.init(rawValue: host)
  }
}

/// Where the app should go next. Set by a control before the app is on screen.
@Observable final class Inbox {
  static let shared = Inbox()
  var destination: Destination?
}

struct OpenScreenIntent: AppIntent {
  static let title: LocalizedStringResource = "Open Better INFO"
  static let supportedModes: IntentModes = .foreground(.immediate)
  @Parameter(title: "Screen") var screen: Destination
  init() {}
  init(_ screen: Destination) { self.screen = screen }
  @MainActor func perform() async throws -> some IntentResult { Inbox.shared.destination = screen; return .result() }
}
