import Foundation
import SwiftSoup

extension InfoParser {
  public static func grades(_ html: String) throws -> GradesPage {
    let doc = try page(html, "Grades") {
      $0.content.firstMatch(of: /(?i)Final Grades|Student Grades|Mid-?Term Grade/) != nil
    }
    let notice = doc.all("h3").first { $0.content.firstMatch(of: /(?i)Final Grades|Mid-Term/) != nil }
    var result = GradesPage(notice: notice?.content ?? "", semester: "", rows: [])
    for row in doc.one("table#listtable")?.rows ?? [] {
      let c = row.values
      if c.count == 1 && c[0].semester { result.semester = c[0] }
      guard c.count >= 7, c[1] != "Dept", !c[1].isEmpty, !c[2].isEmpty else { continue }
      result.rows.append(.init(seq: c[0], dept: c[1], number: c[2].number, title: c[3],
                               midterm: c[4], final: c[5], instructor: c[6], credits: c[2].credits))
    }
    try require(!result.rows.isEmpty || !hasRecords(doc.all("table").flatMap(\.rows), isCourseNumber), "Grades rows")
    return result
  }

  public static func transcript(_ html: String) throws -> [TranscriptTerm] {
    let doc = try page(html, "Transcript") {
      $0.content.firstMatch(of: /(?i)Unofficial Transcript|Transcript Information|Cumulative Chapel:/) != nil
    }
    let table = doc.all("table").first { $0.rows.contains { $0.cells.count == 2 && $0.values[0].semester } }
    var terms = [TranscriptTerm]()
    for row in table?.rows ?? [] {
      let c = row.values
      if c.count == 2 && c[0].semester {
        terms.append(.init(semester: c[0], institution: c[1], note: "", courses: [],
          semesterTotals: .init(), obuTotals: .init(), cumulativeTotals: .init(), chapelCredits: 0))
        continue
      }
      guard let i = terms.indices.last else { continue }
      if let nested = row.one("table") {
        for sub in nested.rows {
          let s = sub.values
          guard s.count >= 5 else { continue }
          var totals = TranscriptTotals()
          totals.attempted = s[1].numeric
          totals.earned = s[2].numeric
          totals.qualityPoints = s[3].numeric
          totals.gpa = s[4].numeric
          switch s[0].lowercased() {
          case "semester": terms[i].semesterTotals = totals
          case "obu": terms[i].obuTotals = totals
          case "cumulative":
            terms[i].cumulativeTotals = totals
            if let m = sub.content.firstMatch(of: /(?i)Chapel:\s*(\d+)/) { terms[i].chapelCredits = Double(m.1) ?? 0 }
          default: break
          }
        }
      } else if c.count == 2, terms[i].note.isEmpty, c[0].firstMatch(of: /(?i)Semester|Term|Full/) != nil {
        terms[i].note = row.content
      } else if c.count >= 8, c[1].wholeMatch(of: /[A-Z]{2,5}/) != nil {
        terms[i].courses.append(.init(isTransfer: c[0] == "T", dept: c[1], number: c[2].number, title: c[3],
          grade: c[6], attempted: c[4].numeric, earned: c[5].numeric, qualityPoints: c[7].numeric))
      }
    }
    try require(!terms.flatMap(\.courses).isEmpty || !hasRecords(doc.all("table").flatMap(\.rows), isCourseNumber), "Transcript courses")
    return terms
  }

  public static func academicStatus(_ html: String) throws -> AcademicStatus {
    let doc = try page(html, "Academic status") { $0.content.contains("General Academic") || $0.content.contains("1st Degree:") }
    var result = AcademicStatus()
    if let m = doc.content.firstMatch(of: /(?i)attended (\d+) out of (\d+) events/) {
      result.artsAttended = Int(m.1) ?? 0
      result.artsRequired = Int(m.2) ?? 0
    }
    for row in doc.all("tr") where row.one("table") == nil {
      let c = row.values
      for (label, value) in zip(c, c.dropFirst()) {
        switch label.lowercased() {
        case "class:": result.classification = value
        case "1st degree:": result.firstDegree = value
        case "2nd degree:": result.secondDegree = value
        default: break
        }
      }
      if c.count >= 5, c[0].wholeMatch(of: /\d{4}-\d{2}/) != nil {
        // Each area is a checkbox picture, not text.
        let marks = row.kids.map { cell in
          let picture = cell.one("img")?.attribute("src").lowercased() ?? ""
          return picture.contains("checkedbox") ? "Done" : picture.contains("emptybox") ? "Not yet" : cell.content
        }
        result.artsYears.append(.init(year: c[0], music: marks[1], art: marks[2], theater: marks[3], survey: marks[4]))
      }
    }
    var semester = ""
    let honors = doc.all("table#displaytable").last { $0.content.contains("Honors Events") }
    for row in honors?.rows ?? [] {
      let text = row.content
      if text.semester { semester = text }
      else if !semester.isEmpty && text.firstMatch(of: /(?i)events? attended/) != nil {
        result.honors.append(.init(semester: semester, summary: text))
      }
    }
    return result
  }

  public static func substitutions(_ html: String) throws -> [Substitution] {
    let doc = try page(html, "Substitutions") { $0.content.firstMatch(of: /(?i)Sub-?Sheet|Substitution Information/) != nil }
    var category = "GENERAL", items = [Substitution]()
    for row in (doc.one("table#listtable, table.mainlist")?.rows ?? []).dropFirst() {
      let c = row.values
      guard c.count >= 4, !c[0].isEmpty || !c[2].isEmpty else { continue }
      if c[0].isEmpty && c[1].isEmpty { category = c[2]; continue }
      items.append(.init(category: category, dept: c[0], number: c[1].number, title: c[2], info: c[3]))
    }
    return items
  }
}
