import Foundation
import SwiftSoup

extension Meeting {
  init(_ pattern: String, _ time: String) {
    var days = [DayCode]()
    let codes = pattern.uppercased().replacingOccurrences(of: "TH", with: "R")
    if !["TBA", "ARR", "ONLINE"].contains(codes) {
      for ch in codes {
        if let day = DayCode(rawValue: String(ch)), !days.contains(day) { days.append(day) }
      }
    }
    self.init(daysText: pattern, timeText: time, days: days, startMinute: nil, endMinute: nil)
    guard let m = time.firstMatch(of: /^(\d{1,2}):(\d\d)\s*-\s*(\d{1,2}):(\d\d)$/),
          let h = Int(m.1), let a = Int(m.2), let k = Int(m.3), let b = Int(m.4),
          h > 0, k > 0, h < 24, k < 24, a < 60, b < 60 else { return }
    let start = (h <= 6 ? h + 12 : h) * 60 + a
    let end = (k <= 6 || (k < 12 && k * 60 + b < start) ? k + 12 : k) * 60 + b
    if end > start { startMinute = start; endMinute = end }
  }
}

extension InfoParser {
  public static func schedule(_ html: String) throws -> [SemesterSchedule] {
    let doc = try page(html, "Student schedule") {
      $0.content.localizedCaseInsensitiveContains("Student Schedule") ||
      $0.all("table#listtable").contains { table in
        table.content.contains("Time Slot") || (table.rows.first?.values.first?.semester == true &&
          table.rows.contains { $0.cells.count >= 9 })
      }
    }
    let terms = doc.all("table#listtable").compactMap { table -> SemesterSchedule? in
      let rows = table.rows
      guard let semester = rows.first?.values.first?.nonempty else { return nil }
      var result = SemesterSchedule(semester: semester, termLabel: "", dateRangeText: "",
        startDate: nil, endDate: nil, totalHours: 0, courses: [])
      for row in rows.dropFirst() {
        var c = row.values
        let text = c.joined(separator: " ")
        if let m = text.firstMatch(of: /Total Semester Hours:\s*([\d.]+)/) {
          result.totalHours = Double(m.1) ?? 0
        } else if c.count <= 3, let m = text.firstMatch(of: #/(\d{1,2}/\d{1,2}/\d{4})\s*-\s*(\d{1,2}/\d{1,2}/\d{4})/#) {
          result.termLabel = c[0]
          result.dateRangeText = c.count > 1 ? c[1] : text
          result.startDate = CalendarDay(obu: String(m.1))
          result.endDate = CalendarDay(obu: String(m.2))
        } else {
          if c.first == "" && c.count >= 10 { c.removeFirst() }
          guard c.count >= 9, !c[1].isEmpty, c[1] != "Dept", !c[2].isEmpty else { continue }
          result.courses.append(.init(seq: c[0], dept: c[1], number: c[2].number, title: c[3],
            timeSlot: c[4], room: c[7], instructor: c[8], meeting: Meeting(c[5], c[6]), credits: c[2].credits))
        }
      }
      return result
    }
    let rows = doc.all("table").flatMap(\.rows)
    try require(!terms.flatMap(\.courses).isEmpty || !hasRecords(rows, isCourseNumber), "Schedule courses")
    // Without times every class would drop off the day view without a word.
    let timed = terms.flatMap(\.courses).filter { $0.meeting.timeText.firstMatch(of: /[1-9]/) != nil }
    try require(timed.isEmpty || timed.contains { $0.meeting.startMinute != nil }, "Schedule times")
    return terms
  }

  private static func options(_ select: Element?) -> [SelectOption] {
    var options = select?.all("option").map {
      SelectOption(value: $0.hasAttr("value") ? $0.attribute("value") : $0.content,
                   label: $0.content, selected: $0.hasAttr("selected"))
    } ?? []
    if !options.isEmpty && !options.contains(where: \.selected) { options[0].selected = true }
    return options
  }

  public static func courseListing(_ html: String) throws -> CourseListingPage {
    let doc = try page(html, "Course listing") { $0.one(".cs-list, select[name=SEM_filt]") != nil }
    let form = doc.all("form").first { $0.one("select[name=SEM_filt]") != nil }
    let fields = (form?.all("input[name], select[name], textarea[name]") ?? []).compactMap { el -> FormField? in
      guard let name = el.attribute("name").nonempty else { return nil }
      let value = switch el.tagName() {
      case "select": options(el).first(where: \.selected)?.value ?? ""
      case "textarea": el.content
      default: el.attribute("value")
      }
      return .init(name: name, value: value)
    }
    let p = doc.one(".pg-info")?.content.firstMatch(of: /(?i)Page (\d+) of (\d+)/)
    var school = "", department = "", offerings = [CourseOffering]()
    for el in doc.one(".cs-list")?.kids ?? [] {
      if el.hasClass("cs-school") { school = el.one(".cs-school-name")?.content ?? el.content }
      if el.hasClass("cs-dept") { department = el.content }
      if el.hasClass("cs-note"), !offerings.isEmpty, let note = el.content.nonempty {
        offerings[offerings.count-1].notes.append(note)
      }
      guard el.hasClass("cs-row"), !el.hasClass("cs-head") else { continue }
      let cols = el.kids
      let c = cols.map(\.content)
      guard c.count >= 13, !c[2].isEmpty, !c[3].isEmpty else { continue }
      let max = Int(c[5]) ?? 0, enrolled = Int(cols[6].one(".cs-seat-count")?.content ?? c[6]) ?? 0
      offerings.append(.init(seq: c[1], dept: c[2], number: c[3].number, title: c[4],
        maxSeats: max, enrolled: enrolled, petitions: Int(c[7]) ?? 0,
        isFull: cols[6].one(".cs-full") != nil || (max > 0 && enrolled >= max),
        timeSlot: c[8], term: c[9], room: c[12], instructor: c.count > 13 ? c[13] : "",
        school: school, departmentName: department, meeting: Meeting(c[10], c[11]), notes: [], credits: c[3].credits))
    }
    try require(!offerings.isEmpty || doc.all(".cs-row").filter { !$0.hasClass("cs-head") }.isEmpty, "Course listing rows")
    return .init(semesters: options(doc.one("select[name=SEM_filt]")), programs: options(doc.one("select[name=MLLOC_filt]")),
      currentPage: p.flatMap { Int($0.1) } ?? 1, totalPages: p.flatMap { Int($0.2) } ?? 1,
      offerings: offerings, filterFields: fields)
  }
}
