import Foundation

extension ScheduleLogic {
  private static func escape(_ text: String) -> String {
    text.replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: ";", with: "\\;").replacingOccurrences(of: ",", with: "\\,")
      .replacing(/\R/, with: "\\n")
  }

  private static func folded(_ text: String) -> String {
    var line = "", count = 0
    for scalar in text.unicodeScalars {
      if count + scalar.utf8.count > 75 {
        line += "\r\n "
        count = 1
      }
      line.unicodeScalars.append(scalar)
      count += scalar.utf8.count
    }
    return line + "\r\n"
  }

  private static func local(_ day: CalendarDay, _ time: Int) -> String {
    String(format: "%04d%02d%02dT%02d%02d00", day.year, day.month, day.day, time / 60, time % 60)
  }

  public static func ics(for schedule: SemesterSchedule, now: Date = .now) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Chicago")!
    let utc = DateFormatter()
    utc.locale = Locale(identifier: "en_US_POSIX")
    utc.timeZone = .gmt
    utc.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
    var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Better INFO//OBU Schedule Export//EN",
                 "CALSCALE:GREGORIAN", "METHOD:PUBLISH", "X-WR-CALNAME:OBU \(escape(schedule.semester))",
                 "X-WR-TIMEZONE:America/Chicago"]
    if let first = schedule.startDate, let last = schedule.endDate, first <= last {
      let start = first.date(calendar: calendar)
      // Finals take the place of classes that week.
      let exams = ExamSchedule.covering(schedule)
      let end = exams.flatMap { calendar.date(byAdding: .day, value: -1, to: $0.days[0].date(calendar: calendar)) } ?? last.date(calendar: calendar)
      let until = utc.string(from: calendar.date(byAdding: .day, value: 1, to: end)!.addingTimeInterval(-1))
      let weekday = calendar.component(.weekday, from: start)
      for course in schedule.courses {
        let meeting = course.meeting
        guard let a = meeting.startMinute, let b = meeting.endMinute, a < b,
              let offset = meeting.days.map({ ($0.weekday - weekday + 7) % 7 }).min(),
              let date = calendar.date(byAdding: .day, value: offset, to: start), date <= end else { continue }
        let day = CalendarDay(date, calendar: calendar)
        let days = meeting.days.map { $0.shortName.prefix(2).uppercased() }.joined(separator: ",")
        let uid = "\(schedule.semester)-\(course.seq.nonempty ?? course.code)-\(days)-\(a)".filter { !$0.isWhitespace }
        lines += ["BEGIN:VEVENT", "UID:better-info-\(escape(uid))@info.obu.edu", "DTSTAMP:\(utc.string(from: now))",
          "DTSTART;TZID=America/Chicago:\(local(day, a))", "DTEND;TZID=America/Chicago:\(local(day, b))",
          "RRULE:FREQ=WEEKLY;BYDAY=\(days);UNTIL=\(until)", "SUMMARY:\(escape(course.code + " - " + course.title))"]
        if !course.room.isEmpty { lines.append("LOCATION:" + escape(course.room)) }
        var details = ["Instructor: \(course.instructor.nonempty ?? "TBA")"]
        if !course.timeSlot.isEmpty { details.append("Time Slot: " + course.timeSlot) }
        if !course.seq.isEmpty { details.append("Seq#: " + course.seq) }
        lines += ["DESCRIPTION:" + escape(details.joined(separator: "\n")), "END:VEVENT"]
        if let exam = exams?.exam(for: course) {
          lines += ["BEGIN:VEVENT", "UID:better-info-final-\(escape(uid))@info.obu.edu", "DTSTAMP:\(utc.string(from: now))",
            "DTSTART;TZID=America/Chicago:\(local(exam.day, exam.start))", "DTEND;TZID=America/Chicago:\(local(exam.day, exam.end))",
            "SUMMARY:\(escape("Final: " + course.title))"]
          if !course.room.isEmpty { lines.append("LOCATION:" + escape(course.room)) }
          lines.append("END:VEVENT")
        }
      }
    }
    lines.append("END:VCALENDAR")
    return lines.map(folded).joined()
  }
}
