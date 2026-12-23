import Foundation
import SwiftSoup

// INFO has no API and changes without notice. A page that no longer makes sense has to fail as a whole, so the app keeps
// its last good copy instead of showing an empty list or a zero balance as if it were true.

extension ParseError {
  /// What went wrong, in words that say nothing about the student.
  public var problem: String {
    switch self {
    case .unexpectedPage(let name): "\(name) page not recognized"
    case .unreadable(let name): "\(name) not found"
    }
  }
}

extension InfoParser {
  /// Throws when a page that was recognized didn't have what it should.
  static func require(_ found: Bool, _ name: String) throws { if !found { throw ParseError.unreadable(name) } }

  /// Rows that hold a record rather than a heading, going by a cell only records have.
  static func hasRecords(_ rows: [Element], _ isRecord: (String) -> Bool) -> Bool {
    rows.contains { row in row.cells.count >= 3 && row.values.contains(where: isRecord) }
  }
  static func isCourseNumber(_ text: String) -> Bool { text.wholeMatch(of: /[0-9]{4}(\.[05])?/) != nil }
  static func isDate(_ text: String) -> Bool { CalendarDay(obu: text) != nil }

  /// The headings the parsers look for. A layout lists the ones that are on the page, never any other text from it.
  private static let labels = [
    "Student Schedule", "Seq#", "Dept", "Course#", "Title", "Time Slot", "Days", "Room", "Instructor", "Total Semester Hours",
    "Final Grades", "Student Grades", "Transcript Information", "General Academic", "1st Degree", "Chapel Seat", "Student Services Information",
    "Box #", "stop at", "My Profile", "Wi-Fi Passphrase", "Current Account Balance", "Statement History", "Pre-Bill Display",
    "Job Board", "Student Sign-off", "Hours Paid", "Unpaid Hours", "Hours Left", "Student Hours Summary", "Degree Plans", "Catalog Year",
  ]

  /// The size of each table and which known headings are there, to tell how a page changed. Holds nothing about the student.
  public static func layout(of html: String) -> String {
    guard let doc = try? SwiftSoup.parse(html) else { return "" }
    let tables = doc.all("table").prefix(10).map { table in
      let name = table.id()
      return "\(name.wholeMatch(of: /[A-Za-z]{1,16}/) != nil ? name : "table") \(table.rows.count)x\(table.rows.map(\.cells.count).max() ?? 0)"
    }
    let text = doc.content.lowercased()
    let found = labels.filter { text.contains($0.lowercased()) }
    return String("\(tables.joined(separator: ", ")); \(found.joined(separator: ", "))".prefix(400))
  }
}
