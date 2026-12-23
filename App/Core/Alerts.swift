import ActivityKit
import InfoKit
import Observation
import UIKit
import UserNotifications

/// Class countdowns and final grade notifications. Both are off until the student turns them on.
/// Everything is scheduled on this phone. No server is involved.
@Observable final class Alerts {
  static let shared = Alerts()

  private(set) var countsDown: Bool
  private(set) var tellsGrades: Bool
  /// Set when iPhone Settings blocks the app's notifications.
  private(set) var isBlocked = false

  @ObservationIgnored private let defaults = UserDefaults.standard
  @ObservationIgnored private var running: Task<Void, Never>?
  @ObservationIgnored private let center = UNUserNotificationCenter.current()

  /// Live Activities to have waiting at once. Later classes get a plain notification until the next sync.
  private static let ahead = 4
  /// iOS keeps 64 pending notifications per app.
  private static let notices = 40

  private init() {
    countsDown = defaults.bool(forKey: "alerts.classes")
    tellsGrades = defaults.bool(forKey: "alerts.grades")
  }

  func setCountsDown(_ on: Bool) async {
    countsDown = on
    defaults.set(on, forKey: "alerts.classes")
    if on { await ask() }
    await sync()
  }

  func setTellsGrades(_ on: Bool) async {
    tellsGrades = on
    defaults.set(on, forKey: "alerts.grades")
    if on { await ask() }
  }

  private func ask() async {
    _ = try? await center.requestAuthorization(options: [.alert, .sound])
    await checkPermission()
  }

  func checkPermission() async { isBlocked = (await center.notificationSettings()).authorizationStatus == .denied }

  // MARK: Class countdowns

  /// Makes the countdowns and notifications match the schedule. Reads the shared copy, so it works while the phone is locked.
  func sync() async {
    let earlier = running
    let task = Task {
      await earlier?.value
      DaysOff.shared.reload()
      let schedules = SharedStore.load(.snapshot, as: Snapshot.self)?.schedules ?? []
      await apply(countsDown ? Self.upcoming(in: schedules, from: .now) : [])
    }
    running = task
    await task.value
  }

  /// Every class and final that ends after `now`, over two weeks.
  static func upcoming(in schedules: [SemesterSchedule], from now: Date) -> [ClassAttributes] {
    let today = Campus.day(Campus.clock(now))
    return (0..<14).flatMap { offset in
      let day = Campus.adding(offset, to: today)
      return ClassSlot.on(day, in: schedules).map {
        ClassAttributes(title: $0.title, room: $0.course.roomText, start: Campus.real(Campus.date(day, minute: $0.start)), end: Campus.real(Campus.date(day, minute: $0.end)))
      }
    }
    .filter { $0.end > now }
  }

  private func apply(_ wanted: [ClassAttributes]) async {
    let now = Date.now
    let next = Array(wanted.prefix(Self.ahead))
    var showing = Set<ClassAttributes>()
    for activity in Activity<ClassAttributes>.activities {
      let isLeft = [.active, .stale, .pending].contains(activity.activityState)
      if isLeft, next.contains(activity.attributes), !showing.contains(activity.attributes) { showing.insert(activity.attributes) } else {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
    }

    // Remembered so a countdown the student swiped away doesn't come back.
    var opened = (defaults.dictionary(forKey: "alerts.opened") as? [String: Double] ?? [:]).filter { $0.value > now.timeIntervalSince1970 }
    var covered = showing
    if ActivityAuthorizationInfo().areActivitiesEnabled {
      for item in next where !showing.contains(item) {
        if item.opens <= now, opened[item.key] != nil { covered.insert(item); continue }
        if (try? Self.request(item, now: now)) != nil { covered.insert(item); opened[item.key] = item.end.timeIntervalSince1970 }
      }
    }
    defaults.set(opened, forKey: "alerts.opened")

    let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("class-") }
    center.removePendingNotificationRequests(withIdentifiers: old)
    guard (await center.notificationSettings()).authorizationStatus == .authorized else { return }
    for item in wanted.filter({ !covered.contains($0) && $0.opens > now }).prefix(Self.notices) {
      let content = UNMutableNotificationContent()
      content.title = "\(item.title) in 15 minutes"
      content.body = "\(item.room), \(item.start.formatted(Campus.time))"
      content.sound = .default
      content.userInfo = ["open": Destination.schedule.rawValue]
      let when = Campus.calendar.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: item.opens)
      try? await center.add(UNNotificationRequest(identifier: "class-\(item.key)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
    }
  }

  private static func request(_ item: ClassAttributes, now: Date) throws {
    // The newest class wins the Dynamic Island when two overlap.
    let content = ActivityContent(state: ClassAttributes.ContentState(), staleDate: item.start > now ? item.start : nil, relevanceScore: item.start.timeIntervalSince1970)
    if item.opens > now {
      let alert = AlertConfiguration(title: "\(item.title) in 15 minutes", body: "\(item.room), \(item.start.formatted(Campus.time))", sound: .default)
      _ = try Activity.request(attributes: item, content: content, pushType: nil, style: .standard, alertConfiguration: alert, start: item.opens)
    } else {
      _ = try Activity.request(attributes: item, content: content)
    }
  }

  /// When iOS should next wake the app: as a class ends, or to look for grades.
  func nextWake(isPostingGrades: Bool) -> Date? {
    let schedules = SharedStore.load(.snapshot, as: Snapshot.self)?.schedules ?? []
    let ends = countsDown ? Self.upcoming(in: schedules, from: .now).first?.end : nil
    return [ends, tellsGrades && isPostingGrades ? Date.now.addingTimeInterval(3600) : nil].compactMap(\.self).min()
  }

  // MARK: Final grades

  /// Compares a newly read grades page with the last one. The first page only sets the starting point.
  func note(_ page: GradesPage) async {
    guard !page.rows.isEmpty else { return }
    let new = Self.new(on: page, since: defaults.stringArray(forKey: "alerts.posted"))
    defaults.set(GradeLogic.posted(page).map { Self.key($0, page) }, forKey: "alerts.posted")
    guard tellsGrades else { return }
    for row in new {
      let content = UNMutableNotificationContent()
      content.title = "Final grade posted"
      content.body = row.title.isEmpty ? row.code : row.title  // never the grade: this shows on the Lock Screen
      content.sound = .default
      content.userInfo = ["open": Destination.grades.rawValue]
      try? await center.add(UNNotificationRequest(identifier: "grade-\(row.id)", content: content, trigger: nil))
    }
  }

  static func key(_ row: GradeRow, _ page: GradesPage) -> String { "\(page.semester)|\(row.id)" }
  static func new(on page: GradesPage, since known: [String]?) -> [GradeRow] {
    known.map { known in GradeLogic.posted(page).filter { !known.contains(key($0, page)) } } ?? []
  }

  /// After sign-out. The choices stay, what was learned about the student doesn't.
  func forget() {
    ["alerts.posted", "alerts.opened"].forEach(defaults.removeObject)
    center.removeAllPendingNotificationRequests()
    center.removeAllDeliveredNotifications()
    Task { await sync() }
  }
}

/// Shows notifications while the app is open, and opens the right screen when one is tapped.
final class NotificationTaps: NSObject, UNUserNotificationCenterDelegate {
  static let shared = NotificationTaps()

  nonisolated func userNotificationCenter(_: UNUserNotificationCenter, willPresent _: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

  nonisolated func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
    guard let name = response.notification.request.content.userInfo["open"] as? String else { return }
    await MainActor.run { Inbox.shared.destination = Destination(rawValue: name) }
  }
}
