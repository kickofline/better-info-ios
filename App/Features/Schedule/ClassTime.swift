import InfoKit
import SwiftUI

/// Class times are Central time, wherever the phone is.
enum Campus {
  static let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Chicago") ?? .current
    return calendar
  }()

  /// The time to show the app at. Debug builds can move it with `-fakeNow 2026-12-10-10-10`.
  static func clock(_ date: Date = .now) -> Date {
    #if DEBUG
    date.addingTimeInterval(shift)
    #else
    date
    #endif
  }

  #if DEBUG
  private static let shift: TimeInterval = {
    guard let text = UserDefaults.standard.string(forKey: "fakeNow") else { return 0 }
    let format = DateFormatter()
    format.timeZone = calendar.timeZone
    format.dateFormat = "yyyy-MM-dd-HH-mm"
    return format.date(from: text)?.timeIntervalSinceNow ?? 0
  }()
  #endif

  static func day(_ date: Date) -> CalendarDay { CalendarDay(date, calendar: calendar) }

  static func minute(_ date: Date) -> Int {
    calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
  }

  static func adding(_ days: Int, to day: CalendarDay) -> CalendarDay {
    let start = day.date(calendar: calendar)
    return CalendarDay(calendar.date(byAdding: .day, value: days, to: start) ?? start, calendar: calendar)
  }

  static func days(from first: CalendarDay, to second: CalendarDay) -> Int {
    calendar.dateComponents([.day], from: first.date(calendar: calendar), to: second.date(calendar: calendar)).day ?? 0
  }

  /// "Tuesday, January 12"
  static func dayText(_ day: CalendarDay) -> String { text(day, .dateTime.weekday(.wide).month(.wide).day()) }
  /// "Tuesday, Jan 12"
  static func shortDayText(_ day: CalendarDay) -> String { text(day, .dateTime.weekday(.wide).month(.abbreviated).day()) }

  private static func text(_ day: CalendarDay, _ format: Date.FormatStyle) -> String {
    var format = format
    format.timeZone = calendar.timeZone
    return day.date(calendar: calendar).formatted(format)
  }

  /// "45 min", "1 hr", "2 hr 5 min"
  static func durationText(_ minutes: Int) -> String {
    let hours = minutes / 60, rest = minutes % 60
    if hours == 0 { return "\(rest) min" }
    return rest == 0 ? "\(hours) hr" : "\(hours) hr \(rest) min"
  }

  /// "today", "tomorrow", "in 21 days"
  static func distanceText(from first: CalendarDay, to second: CalendarDay) -> String {
    switch days(from: first, to: second) {
    case ...0: "today"
    case 1: "tomorrow"
    case let count: "in \(count) days"
    }
  }
}

/// One class on one day, with the semester it belongs to.
struct ClassSlot: Identifiable, Hashable {
  let course: ScheduledCourse
  let semester: String
  let start: Int
  let end: Int
  var id: String { semester + course.id }
  var route: Route { .scheduledCourse(course, semester: semester) }

  static func on(_ day: CalendarDay, in schedules: [SemesterSchedule]) -> [ClassSlot] {
    schedules.flatMap { schedule in
      ScheduleLogic.courses(in: [schedule], on: day, calendar: Campus.calendar).compactMap { course in
        guard let start = course.meeting.startMinute, let end = course.meeting.endMinute else { return nil }
        return ClassSlot(course: course, semester: schedule.semester, start: start, end: end)
      }
    }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
  }

  /// The first day from `day` on that has a class accepted by `matches`.
  static func nextDay(from day: CalendarDay, in schedules: [SemesterSchedule], where matches: (ClassSlot) -> Bool = { _ in true }) -> (day: CalendarDay, slots: [ClassSlot])? {
    for offset in 0..<370 {
      let candidate = Campus.adding(offset, to: day)
      let slots = on(candidate, in: schedules).filter(matches)
      if !slots.isEmpty { return (candidate, slots) }
    }
    return nil
  }
}

extension ScheduledCourse {
  /// "Scott Anderson" from INFO's "Anderson, Scott".
  var instructorName: String {
    let parts = instructor.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
    guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return instructor }
    return "\(parts[1]) \(parts[0])"
  }
  var roomText: String { room.isEmpty ? "Room TBA" : room }
  var isTimed: Bool { meeting.startMinute != nil && meeting.endMinute != nil && !meeting.days.isEmpty }
}

/// A class in a list: time on the left, then the course and room.
struct ClassRow: View {
  let slot: ClassSlot
  @Environment(\.dynamicTypeSize) private var typeSize
  private var isStacked: Bool { typeSize > .xLarge }
  @ScaledMetric(relativeTo: .subheadline) private var timeWidth = 76

  var body: some View {
    let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
    layout {
      VStack(alignment: .leading, spacing: 2) {
        Text(ScheduleLogic.timeText(slot.start))
        Text(ScheduleLogic.timeText(slot.end)).foregroundStyle(.secondary)
      }
      .font(.subheadline.monospacedDigit())
      .frame(minWidth: isStacked ? nil : timeWidth, alignment: .leading)
      VStack(alignment: .leading, spacing: 2) {
        Text(slot.course.code).font(.headline)
        Text(slot.course.title).font(.subheadline).foregroundStyle(.secondary)
      }
      if !isStacked { Spacer(minLength: 0) }
      Text(slot.course.roomText).font(.subheadline.weight(.medium))
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(slot.course.code), \(slot.course.title), \(ScheduleLogic.timeText(slot.start)) to \(ScheduleLogic.timeText(slot.end)), \(slot.course.roomText)")
  }
}
