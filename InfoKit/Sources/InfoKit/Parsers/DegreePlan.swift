import Foundation
import SwiftSoup

extension InfoParser {
  public static func degreePlans(_ html: String) throws -> [DegreePlanSummary] {
    let doc = try page(html, "Degree plans") {
      $0.content.contains("List of Degree Plans") || $0.one("table.mainlist a[href*=SMTRCK]") != nil
    }
    return (doc.one("table.mainlist")?.rows ?? []).dropFirst().compactMap { row in
      let c = row.values
      guard c.count >= 9, let href = row.cells[0].one("a[href*=SMTRCK]")?.attribute("href"),
            let id = href.firstMatch(of: /(?i)\bSMTRCK=([^&#]+)/)?.1 else { return nil }
      return .init(id: String(id), degree: c[1], type: c[2], created: c[4], declared: c[5],
        major: c[6], catalogYear: c[7], plannedGraduation: c[8], createdBy: c.count > 9 ? c[9] : "")
    }
  }

  private static func status(_ c: [String]) -> DegreePlanCourse.Status {
    switch c[6].uppercased().trimmingCharacters(in: CharacterSet(charactersIn: "+-")) {
    case "IP": .inProgress
    case "F", "W", "WF", "WP", "I", "NC", "U", "AU": .unplaced
    case "": c[9].isEmpty ? .unplaced : .planned
    default: c[7].uppercased() == "T" ? .transfer : .completed
    }
  }

  public static func degreePlan(_ html: String, id: String) throws -> DegreePlan {
    let doc = try page(html, "Degree plan") { $0.content.contains("Degree:") && $0.content.contains("Catalog Year:") }
    let fields = doc.all("td").filter { $0.one("table") == nil }.map(\.content)
    func value(_ label: String) -> String {
      fields.first { $0.lowercased().hasPrefix(label.lowercased() + ":") }.map { String($0.dropFirst(label.count + 1)).clean } ?? ""
    }
    let advisor = fields.first { $0.contains("Advisor:") }?.components(separatedBy: "Advisor:").last?.clean ?? ""
    var plan = DegreePlan(id: id, degree: value("Degree"), major: value("Major"), minor: value("Minor"),
      catalogYear: value("Catalog Year"), advisor: advisor, plannedGraduation: value("Planned Graduation"),
      dateDeclared: value("Date Degree Declared"), sections: [], courses: [])
    var section = "GENERAL"
    for (index, row) in (doc.one("table.mainlist")?.rows ?? []).enumerated().dropFirst() {
      let c = row.values
      if c.count == 2 && c[0].isEmpty && !c[1].isEmpty {
        section = c[1]
        if !plan.sections.contains(section) { plan.sections.append(section) }
      } else if c.count >= 10 && (!c[2].isEmpty || !c[4].isEmpty) {
        plan.courses.append(.init(id: "\(id)|\(index)", section: section, dept: c[2], number: c[3].number,
          title: c[4], grade: c[6], term: c[9], level: c.count > 10 ? c[10] : "",
          hours: c[5].numeric > 0 ? c[5].numeric : c[3].credits, status: status(c), notes: [], transferSource: nil))
      } else if let i = plan.courses.indices.last, plan.courses[i].section == section {
        if c.count == 5 && c[4].localizedCaseInsensitiveContains("transfer") {
          plan.courses[i].transferSource = "\(c[2]) \(c[3].number) (\(c[4]))".clean
        } else if c.count == 3 {
          if c[1].lowercased() == "not required" { plan.courses[i].status = .notRequired }
          if !c[2].isEmpty { plan.courses[i].notes.append(c[2]) }
        }
      }
    }
    return plan
  }
}
