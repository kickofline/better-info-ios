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

  /// The real moment for a time on `clock`.
  static func real(_ date: Date) -> Date {
    #if DEBUG
    date.addingTimeInterval(-shift)
    #else
    date
    #endif
  }

  #if DEBUG
  private static let shift: TimeInterval = {
    // iOS starts the app without launch arguments when a countdown opens, so the last run's clock is kept for that.
    let defaults = UserDefaults.standard
    guard let text = defaults.string(forKey: "fakeNow") else {
      let isRecent = Date.now.timeIntervalSince1970 - defaults.double(forKey: "fakeShiftAt") < 600
      return isRecent && !ProcessInfo.processInfo.arguments.contains("-mock") ? defaults.double(forKey: "fakeShift") : 0
    }
    let format = DateFormatter()
    format.timeZone = calendar.timeZone
    format.dateFormat = "yyyy-MM-dd-HH-mm"
    let shift = format.date(from: text)?.timeIntervalSinceNow ?? 0
    defaults.set(shift, forKey: "fakeShift")
    defaults.set(Date.now.timeIntervalSince1970, forKey: "fakeShiftAt")
    return shift
  }()
  #endif

  /// Clock times shown in campus time.
  static var time: Date.FormatStyle {
    var style = Date.FormatStyle.dateTime.hour().minute()
    style.timeZone = calendar.timeZone
    return style
  }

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

  static func date(_ day: CalendarDay, minute: Int) -> Date {
    calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day.date(calendar: calendar)) ?? day.date(calendar: calendar)
  }

  /// "Tuesday, January 12"
  static func dayText(_ day: CalendarDay) -> String { text(day, .dateTime.weekday(.wide).month(.wide).day()) }
  /// "Tuesday, Jan 12"
  static func shortDayText(_ day: CalendarDay) -> String { text(day, .dateTime.weekday(.wide).month(.abbreviated).day()) }

  /// "Mon, Jan 12"
  static func shortestDayText(_ day: CalendarDay) -> String { text(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
  /// "January 2027"
  static func monthText(_ day: CalendarDay) -> String { text(day, .dateTime.month(.wide).year()) }
  /// "M"
  static func weekdayLetter(_ day: CalendarDay) -> String { text(day, .dateTime.weekday(.narrow)) }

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

/// One class or final on one day, with the semester it belongs to.
struct ClassSlot: Identifiable, Hashable {
  let course: ScheduledCourse
  let semester: String
  let start: Int
  let end: Int
  var isFinal = false
  var id: String { semester + course.id }
  var title: String { isFinal ? "Final: \(course.title)" : course.title }

  static func on(_ day: CalendarDay, in schedules: [SemesterSchedule]) -> [ClassSlot] {
    if DaysOff.shared.contains(day) { return [] }
    return schedules.flatMap { schedule in
      // Finals take the place of classes that week.
      if let exams = ExamSchedule.covering(schedule), exams.days.contains(day) { return finals(schedule, exams).filter { $0.day == day }.map(\.slot) }
      return ScheduleLogic.courses(in: [schedule], on: day, calendar: Campus.calendar).compactMap { course in
        guard let start = course.meeting.startMinute, let end = course.meeting.endMinute else { return nil }
        return ClassSlot(course: course, semester: schedule.semester, start: start, end: end)
      }
    }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
  }

  static func finals(_ schedule: SemesterSchedule, _ exams: ExamSchedule) -> [(day: CalendarDay, slot: ClassSlot)] {
    schedule.courses.compactMap { course in
      exams.exam(for: course).map { ($0.day, ClassSlot(course: course, semester: schedule.semester, start: $0.start, end: $0.end, isFinal: true)) }
    }.sorted { ($0.day, $0.slot.start) < ($1.day, $1.slot.start) }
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
