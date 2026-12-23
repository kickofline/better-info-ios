import Foundation

/// When OBU gives each class's final. The class's time slot, the letter INFO lists next to it, decides.
public struct ExamSchedule: Sendable, Hashable {
  public struct Exam: Sendable, Hashable {
    public var day: CalendarDay
    public var start, end: Int
  }

  public let name: String
  public let days: [CalendarDay]
  private let exams: [String: Exam]

  /// OBU posts a new one each semester at obu.edu/academics/semester-exam-schedule.php.
  public static let all = [spring2027]

  /// The exam schedule for a semester, if the app has it.
  public static func covering(_ semester: SemesterSchedule) -> ExamSchedule? {
    guard let start = semester.startDate, let end = semester.endDate else { return nil }
    return all.first { start <= $0.days[0] && $0.days[0] <= end }
  }

  /// Nil when the class has no exam time: chapel, labs, and classes that don't fit one time slot.
  public func exam(for course: ScheduledCourse) -> Exam? {
    let slot = course.timeSlot.clean.uppercased()
    if !slot.isEmpty { return exams[slot] }
    // INFO leaves the slot out for some classes. Only an exact match on days and time is safe to use.
    guard let start = course.meeting.startMinute else { return nil }
    let days = Set(course.meeting.days)
    if days == [.mon, .wed, .fri] || days == [.mon, .wed] { return Self.mwf[start].flatMap { exams[$0] } }
    if days == [.tue, .thu] { return Self.tth[start].flatMap { exams[$0] } }
    return nil
  }

  private static let mwf = [480: "A", 540: "C", 600: "E", 660: "G", 720: "H", 780: "J", 840: "L", 900: "N", 960: "O"]
  private static let tth = [510: "B", 660: "F", 750: "I", 840: "K", 930: "M"]

  private static let spring2027 = ExamSchedule(name: "Spring 2027", first: CalendarDay(year: 2027, month: 5, day: 3), rows: [
    (480, 580, ["C", "G", "A", "B", "F"]),
    (660, 760, ["O", "L", "J", "H", "N"]),
    (840, 940, ["I", "M", "K", "E", nil]),
    (1080, 1230, ["X", "Y", nil, nil, nil]),
  ])

  /// `rows` read like OBU's sheet: one exam time across Monday to Friday.
  private init(name: String, first: CalendarDay, rows: [(start: Int, end: Int, slots: [String?])]) {
    let days = (0..<5).map { CalendarDay(year: first.year, month: first.month, day: first.day + $0) }
    var exams = [String: Exam]()
    for row in rows { for (day, slot) in zip(days, row.slots) { if let slot { exams[slot] = Exam(day: day, start: row.start, end: row.end) } } }
    self.name = name; self.days = days; self.exams = exams
  }
}

public enum GradeLogic {
  /// Classes with a final grade on INFO.
  public static func posted(_ page: GradesPage) -> [GradeRow] {
    page.rows.filter { !$0.final.clean.isEmpty && $0.final.clean.uppercased() != "N/A" }
  }

  /// Whether a final grade could appear about now, so it's worth reading the page again.
  public static func isPosting(_ page: GradesPage?, schedules: [SemesterSchedule], on day: CalendarDay) -> Bool {
    if let page, !page.rows.isEmpty, posted(page).count >= page.rows.filter({ $0.credits > 0 }).count { return false }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    func days(after other: CalendarDay) -> Int {
      calendar.dateComponents([.day], from: other.date(calendar: calendar), to: day.date(calendar: calendar)).day ?? .max
    }
    // INFO says when they're due: "Final Grades for Fall Semester will be available on 12/22/2026 at 12:00 p.m."
    let promised = (page?.notice.firstMatch(of: #/\d{1,2}/\d{1,2}/\d{4}/#)).flatMap { CalendarDay(obu: String($0.0)) }
    if let promised, (-3...21).contains(days(after: promised)) { return true }
    return schedules.compactMap(\.endDate).contains { (-7...21).contains(days(after: $0)) }
  }
}

public extension Catalog {
  /// The catalog's full title for INFO's shortened one: "Video Game Development" for "VIDEO GAME DEVT".
  /// Keeps INFO's when the catalog only has a general title, like "Special Topics", or a different course.
  static func fullTitle(_ code: String, info title: String) async -> String {
    let full = await course(code)?.title.clean ?? ""
    let isGeneral = full.firstMatch(of: /(?i)\b(topics?|topical|special|selected|independent|seminar)\b/) != nil
    if !full.isEmpty, !isGeneral, title.isEmpty || full.first?.uppercased() == title.first?.uppercased() { return full }
    // "CHAPEL" reads better as "Chapel". Longer shortened titles stay as INFO wrote them.
    return title.wholeMatch(of: /[A-Z]{5,}/) != nil ? title.capitalized : title
  }

  static func withFullTitles(_ schedules: [SemesterSchedule]) async -> [SemesterSchedule] {
    var all = schedules
    for i in all.indices { for j in all[i].courses.indices {
      all[i].courses[j].title = await fullTitle(all[i].courses[j].code, info: all[i].courses[j].title)
    } }
    return all
  }

  static func withFullTitles(_ page: GradesPage) async -> GradesPage {
    var page = page
    for i in page.rows.indices { page.rows[i].title = await fullTitle(page.rows[i].code, info: page.rows[i].title) }
    return page
  }
}
