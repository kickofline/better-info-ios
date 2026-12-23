import Foundation

public extension CalendarDay {
  init?(obu: String) {
    guard let m = obu.clean.wholeMatch(of: #/(\d{1,2})/(\d{1,2})/(\d{4})/#),
          let month = Int(m.1), let day = Int(m.2), let year = Int(m.3), year > 0 else { return nil }
    self.init(year: year, month: month, day: day)
    let calendar = Calendar(identifier: .gregorian)
    guard CalendarDay(date(calendar: calendar), calendar: calendar) == self else { return nil }
  }

  init(_ date: Date, calendar: Calendar = .current) {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    self.init(year: c.year!, month: c.month!, day: c.day!)
  }

  var obuText: String { String(format: "%02d/%02d/%04d", month, day, year) }

  func date(calendar: Calendar = .current) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day))!
  }
}

public enum ScheduleLogic {
  public static func current(_ all: [SemesterSchedule], on day: CalendarDay) -> SemesterSchedule? {
    let dated = all.filter { $0.startDate != nil }.sorted { $0.startDate! < $1.startDate! }
    return dated.first { $0.startDate! <= day && day <= ($0.endDate ?? day) }
      ?? dated.first { day < $0.startDate! } ?? dated.last ?? all.first
  }

  public static func courses(in all: [SemesterSchedule], on day: CalendarDay, calendar: Calendar = .current) -> [ScheduledCourse] {
    let weekday = calendar.component(.weekday, from: day.date(calendar: calendar))
    return all.filter { ($0.startDate ?? day) <= day && day <= ($0.endDate ?? day) }
      .flatMap(\.courses).filter {
        $0.meeting.startMinute != nil && $0.meeting.endMinute != nil && $0.meeting.days.contains { $0.weekday == weekday }
      }.sorted { $0.meeting.startMinute! < $1.meeting.startMinute! }
  }

  public static func conflicts(_ a: Meeting, _ b: Meeting) -> Bool {
    guard let start = a.startMinute, let end = a.endMinute,
          let otherStart = b.startMinute, let otherEnd = b.endMinute else { return false }
    return start < otherEnd && otherStart < end && a.days.contains(where: b.days.contains)
  }

  public static func timeText(_ minute: Int) -> String {
    let hour = minute / 60
    return String(format: "%d:%02d %@", hour % 12 == 0 ? 12 : hour % 12, minute % 60, hour >= 12 ? "PM" : "AM")
  }
}

public enum WorkStudyLogic {
  public static let hoursRange: ClosedRange<Double> = 0.01...25
  public static func hours(from start: Date, to end: Date) -> Double {
    let finish = end <= start ? Calendar.current.date(byAdding: .day, value: 1, to: end)! : end
    return (finish.timeIntervalSince(start) / 36).rounded() / 100
  }

  public static func submission(form: WorkStudyForm, day: CalendarDay, hours: Double) -> [FormField]? {
    guard hoursRange.contains(hours), ["add", "change", "edit"].contains(form.mode.clean.lowercased()) else { return nil }
    return form.hiddenFields + [.init(name: "SPDATE", value: day.obuText),
      .init(name: "SPHRS", value: String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), hours)),
      .init(name: "mode", value: form.mode)]
  }

  public static func deletion(form: WorkStudyForm) -> [FormField]? {
    guard form.mode.clean.lowercased() == "delete" else { return nil }
    var fields = form.hiddenFields
    for (name, value) in [("SPDATE", form.dateText), ("SPHRS", form.hoursText)] {
      if !value.isEmpty && !fields.contains(where: { $0.name.uppercased() == name }) {
        fields.append(.init(name: name, value: value))
      }
    }
    return fields + [.init(name: "mode", value: form.mode)]
  }
}

public enum GPA {
  public static func points(_ grade: String) -> Double? {
    ["A": 4, "B": 3, "C": 2, "D": 1, "F": 0][grade.clean.uppercased()]
  }

  public struct Projection: Sendable, Equatable {
    public var termHours, termGPA, obuGPA, cumulativeGPA: Double
    public init(termHours: Double, termGPA: Double, obuGPA: Double, cumulativeGPA: Double) {
      self.termHours = termHours; self.termGPA = termGPA; self.obuGPA = obuGPA; self.cumulativeGPA = cumulativeGPA
    }
  }

  public static func project(rows: [GradeRow], picked: [String: String], latest: TranscriptTerm?) -> Projection {
    var hours = 0.0, quality = 0.0
    for row in rows where row.credits > 0 {
      guard let value = points(picked[row.id] ?? row.final) else { continue }
      hours += row.credits
      quality += value * row.credits
    }
    func average(_ base: TranscriptTotals?) -> Double {
      let total = hours + (base?.attempted ?? 0)
      return total > 0 ? (quality + (base?.qualityPoints ?? 0)) / total : 0
    }
    return .init(termHours: hours, termGPA: average(nil), obuGPA: average(latest?.obuTotals),
                 cumulativeGPA: average(latest?.cumulativeTotals))
  }
}

public struct CatalogCourse: Codable, Sendable, Hashable, Identifiable {
  public var id: String { code }
  public var code, title: String
  public var min, max: Double?
  public var subjName, desc, prereqText, coreqText, offeredText: String?
}

public enum Catalog {
  private struct Year: Decodable { let courses: [CatalogCourse] }
  private static let index = Task.detached(priority: .utility) {
    var courses = [String: CatalogCourse]()
    for file in (Bundle.module.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? []).sorted(by: { $0.path < $1.path }) {
      guard file.lastPathComponent.hasPrefix("catalog-"), let data = try? Data(contentsOf: file),
            let year = try? JSONDecoder().decode(Year.self, from: data) else { continue }
      for course in year.courses { courses[course.code] = course }
    }
    return courses
  }

  public static func course(_ code: String) async -> CatalogCourse? {
    await index.value[code.clean.uppercased().number]
  }

  public static func search(_ query: String, limit: Int = 50) async -> [CatalogCourse] {
    guard limit > 0 else { return [] }
    let q = query.clean.lowercased()
    let matches = await index.value.values.filter {
      q.isEmpty || $0.code.lowercased().contains(q) || $0.title.lowercased().contains(q) ||
        $0.subjName?.lowercased().contains(q) == true
    }
    return Array(matches.sorted { $0.code < $1.code }.prefix(limit))
  }
}

public enum RequestPolicy {
  private static let routes = Set([
    "p4lmenu", "landingpage", "dplist", "dplan", "stusched", "classsched", "grades", "sttrans",
    "genacademic", "subsheet", "stuservinfo", "uspsbox", "stuprofile", "fininfo", "regbill",
    "p3calendar", "jobboard", "ws_stuhours", "ws_stuhrssummary"
  ].map { "/info/p3/\($0).php" })

  public static func allowsAutomaticGet(_ url: URL) -> Bool {
    guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
          parts.user == nil, parts.password == nil, let host = parts.percentEncodedHost?.lowercased() else { return false }
    switch (parts.scheme?.lowercased(), host) {
    case ("https", "info.obu.edu"): guard parts.port == nil || parts.port == 443 else { return false }
    case ("http", "localhost"), ("http", "127.0.0.1"): break
    default: return false
    }
    let path = parts.percentEncodedPath.lowercased()
    guard routes.contains(path) else { return false }
    // Check the wire spelling as well. PHP can interpret array suffixes, spaces and alternate separators.
    for field in (parts.percentEncodedQuery ?? "").split(separator: "&") {
      let pair = field.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
      guard let name = pair.first, name.wholeMatch(of: /[A-Za-z0-9_-]+/) != nil,
            !field.contains(";"), !field.contains("%") else { return false }
      if name.lowercased() == "task" {
        guard path == "/info/p3/ws_stuhours.php", pair.count == 2, pair[1].lowercased() == "beginmanage" else { return false }
      }
    }
    return true
  }
}
