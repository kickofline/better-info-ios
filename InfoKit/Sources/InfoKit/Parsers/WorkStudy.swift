import Foundation
import SwiftSoup

extension InfoParser {
  private static func totals(_ doc: Document) -> WorkStudyTotals {
    var t = WorkStudyTotals()
    if let m = doc.one("h2")?.content.firstMatch(of: /(?i)Workstudy Time for (.+?) in (.+)$/) {
      t.supervisor = String(m.1)
      t.department = String(m.2)
    }
    for row in doc.all("tr") where row.one("table") == nil && row.cells.count >= 2 {
      let c = row.values
      for i in stride(from: 0, to: c.count - 1, by: 2) {
        let label = c[i].lowercased(), value = c[i+1].numeric
        if label.hasPrefix("hours paid") { t.hoursPaid = value }
        if label.hasPrefix("amount paid") { t.amountPaid = value }
        if label.hasPrefix("unpaid hours:") { t.unpaidHours = value }
        if label.hasPrefix("available hours") { t.availableHours = value }
        if label.hasPrefix("available amount") { t.availableAmount = value }
        if label.hasPrefix("hours left") { t.hoursLeft = value }
      }
    }
    for (amount, hours) in [(t.amountPaid, t.hoursPaid), (t.availableAmount, t.availableHours)] where hours > 0 && amount > 0 {
      t.hourlyRate = (amount / hours * 100).rounded() / 100
      break
    }
    return t
  }

  private static func changeForm(_ el: Element) -> WorkStudyForm {
    let hidden = el.all("input[type=hidden]").compactMap { input -> FormField? in
      guard let name = input.attribute("name").nonempty else { return nil }
      return .init(name: name, value: input.attribute("value"))
    }
    return .init(action: el.attribute("action").nonempty ?? "WS_StuHours.php",
      mode: el.one("input[type=submit][name=mode], button[name=mode], #submitbutton")?.attribute("value") ?? "",
      dateText: el.one("input[name=SPDATE], #SPDATE")?.attribute("value") ?? "",
      hoursText: el.one("input[name=SPHRS], #SPHRS")?.attribute("value") ?? "", hiddenFields: hidden)
  }

  static func pageNumber(_ doc: Document, previous: Bool) -> Int? {
    let link = previous ? "prevlink" : "nextlink"
    if let el = doc.one("#\(link)top"), !el.hasClass("nondisp"),
       let m = el.attribute("href").firstMatch(of: /(?i)[?&]page=(\d+)/) { return Int(m.1) }
    // Only INFO's literal numeric comparisons are evaluated. No script is executed.
    for script in doc.all("script") {
      for m in script.data().matches(of: /if\s*\(\s*(\d+)\s*(>|==)\s*(\d+)\s*\)\s*\{([^{}]*)\}/) {
        guard let a = Int(m.1), let b = Int(m.3),
              previous ? (m.2 == ">" && a > b) : (m.2 == "==" && a == b),
              let page = m.4.firstMatch(of: /(?i)\bpage=(\d+)/), let n = Int(page.1), n > 0 else { continue }
        return n
      }
    }
    return nil
  }

  public static func workStudy(_ html: String) throws -> WorkStudyPage {
    let doc = try page(html, "Work study") {
      guard $0.content.firstMatch(of: /(?i)Student Hours Summary|Date Paid Hours/) == nil else { return false }
      return $0.one("#changeform, #prevlinktop, #nextlinktop, svg[aria-label=Locked]") != nil ||
        $0.content.firstMatch(of: /(?i)Work\s*Study\s*-?\s*Student Hours|Student Sign-off|Hours Paid:/) != nil ||
        $0.one("#listtable")?.rows.contains { $0.cells.count >= 6 && CalendarDay(obu: $0.values[1]) != nil } == true
    }
    var entries = [WorkStudyEntry]()
    for row in doc.one("table#listtable")?.rows ?? [] {
      let cells = row.cells
      guard cells.count >= 6, cells[0].tagName() != "th", row.one("#changeform") == nil else { continue }
      let locked = row.one("[aria-label=Locked], [title=Locked], [alt=Locked]") != nil || cells[0].content.contains("Locked")
      try row.select("svg").remove()
      let c = row.values
      guard !c[1].isEmpty else { continue }
      let actions = cells[0].all("a[href]").compactMap { a -> WorkStudyAction? in
        guard let href = a.attribute("href").nonempty, href != "#" else { return nil }
        let image = a.one("img, image")
        let title = a.attribute("title").nonempty ?? image?.attribute("title").nonempty ?? image?.attribute("alt").nonempty
        return .init(label: title?.clean ?? a.content.nonempty ?? "Action", href: href)
      }
      entries.append(.init(index: entries.count, dateText: c[1], date: CalendarDay(obu: c[1]), hours: c[2].numeric,
        studentSignoff: c[3], supervisorSignoff: c[4], dateProcessed: c[5],
        locked: actions.isEmpty && (locked || (!c[3].isEmpty && !c[4].isEmpty)), actions: actions))
    }
    try require(!entries.isEmpty || !hasRecords(doc.one("table#listtable")?.rows ?? [], isDate), "Work study entries")
    return .init(totals: totals(doc), entries: entries, form: doc.one("form#changeform").map(changeForm),
      previousPage: pageNumber(doc, previous: true), nextPage: pageNumber(doc, previous: false), message: doc.validation)
  }

  public static func workStudySummary(_ html: String) throws -> WorkStudySummary {
    let doc = try page(html, "Work study summary") {
      $0.content.firstMatch(of: /(?i)Student Hours Summary|Date Paid Hours/) != nil
    }
    let rows = (doc.one("table#listtable")?.rows ?? []).compactMap { row -> WorkStudySummary.Row? in
      let c = row.values
      guard c.count >= 2, row.cells[0].tagName() != "th", !c[0].isEmpty else { return nil }
      return .init(label: c[0], hours: c[1].numeric)
    }
    return .init(totals: totals(doc), rows: rows)
  }
}
