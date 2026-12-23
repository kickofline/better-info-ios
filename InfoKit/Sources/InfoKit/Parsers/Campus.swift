import Foundation
import SwiftSoup

private extension Element {
  var lines: [String] {
    var result = [String](), line = ""
    for node in getChildNodes() {
      if let el = node as? Element, el.tagName() == "br" {
        if !line.clean.isEmpty { result.append(line.clean) }
        line = ""
      } else if let text = node as? TextNode { line += text.getWholeText() }
      else if let el = node as? Element { line += el.content }
    }
    if !line.clean.isEmpty { result.append(line.clean) }
    return result
  }

  var pairs: [LabeledValue] {
    var fields = [LabeledValue]()
    for row in rows {
      let cells = row.cells
      for i in stride(from: 0, to: cells.count - 1, by: 2) {
        let labels = cells[i].lines, values = cells[i+1].lines
        let split = labels.count > 1 && labels.count == values.count
        for (key, value) in zip(split ? labels : [cells[i].content], split ? values : [values.joined(separator: ", ")]) {
          let label = key.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
          if !label.isEmpty && !value.isEmpty { fields.append(.init(label: label, value: value)) }
        }
      }
    }
    return fields
  }
}

extension InfoParser {
  public static func housing(_ html: String) throws -> Housing {
    let doc = try page(html, "Housing") {
      $0.content.firstMatch(of: /(?i)Student Services Information|Chapel Seat:|Student Address:/) != nil &&
        !$0.content.contains("My Profile")
    }
    var h = Housing()
    for row in doc.all("tr") {
      let cells = row.cells
      guard cells.count >= 2 else { continue }
      let label = cells[0].content.lowercased(), value = cells[1].content
      switch label {
      case "student address:":
        h.residenceHall = cells[1].lines.first ?? ""
        h.room = cells[1].lines.dropFirst().first ?? ""
      case "roommate:": h.roommate = value
      case "chapel seat:": // Without an assigned seat INFO still prints the empty labels "Row: Seat:".
        h.chapelSeat = value.replacing(/(?i)(row|seat):/, with: "").contains(where: \.isLetter) || value.contains(where: \.isNumber) ? value : ""
      case "cumulative chapel credits:": h.chapelCredits = Int(value) ?? 0
      default:
        if let m = label.firstMatch(of: #/absences as of ([\d/]+)/#) {
          h.chapelAsOf = String(m.1)
          h.chapelAbsences = Int(value) ?? 0
        }
      }
    }
    return h
  }

  public static func postOfficeBox(_ html: String) throws -> PostOfficeBox {
    let doc = try page(html, "Post office box") { $0.content.firstMatch(of: /(?i)Box\s*#|Post Office Key/) != nil }
    var box = PostOfficeBox()
    let text = doc.content
    box.number = text.firstMatch(of: /(?i)Box\s*#\s*(\d+)/).map { String($0.1) } ?? ""
    box.combination = text.matches(of: /(?i)stop at (\d+)/).map { String($0.1) }
    box.steps = (doc.body()?.lines ?? []).compactMap { line in
      line.firstMatch(of: /^\d+[.)]\s*(.+)/).map { String($0.1) }
    }
    // Half a combination is worse than none.
    try require([0, 3].contains(box.combination.count), "PO box combination")
    return box
  }

  public static func profile(_ html: String) throws -> StudentProfile {
    let doc = try page(html, "Profile") {
      $0.content.contains("My Profile") || $0.content.contains("Mailing:") || $0.content.contains("Wi-Fi Passphrase:")
    }
    var profile = StudentProfile()
    let tables = doc.all("table")
    let info = tables.last { $0.content.contains("Name:") && ($0.content.contains("Mailing:") || $0.content.contains("OBU Box:")) }
    for field in info?.pairs ?? [] {
      switch field.label.lowercased() {
      case "name": profile.fullName = field.value
      case "preferred", "preferred name": profile.preferredName = field.value
      case "campus phone": profile.campusPhone = field.value
      case "obu box": profile.obuBox = field.value
      case "mailing": profile.mailingAddress = field.value
      case "appl email address", "email": profile.email = field.value
      default: profile.extra.append(field)
      }
    }
    for table in tables where table.rows.first?.cells.first?.content.lowercased() == "relation:" {
      var contact = Contact()
      switch profile.contacts.count {
      case 0: contact.role = "Primary contact"
      case 1: contact.role = "Secondary contact"
      default: contact.role = "Contact \(profile.contacts.count + 1)"
      }
      for field in table.pairs {
        let key = field.label.lowercased()
        if key == "relation" { contact.relation = field.value }
        else if key == "contact" { contact.name = field.value }
        else if key == "address" { contact.address = field.value }
        else if (key.contains("phone") || key.contains("cell")) && contact.phone.isEmpty { contact.phone = field.value }
        else if key.contains("email") { contact.email = field.value }
        else { contact.extra.append(field) }
      }
      if !table.pairs.isEmpty { profile.contacts.append(contact) }
    }
    for row in doc.all("tr") {
      let c = row.values
      for (label, value) in zip(c, c.dropFirst()) {
        switch label.lowercased() {
        case "in room wi-fi name:": profile.wifi.name = value
        case "wi-fi passphrase:": profile.wifi.passphrase = value
        case "student address:": profile.residence = value
        default: break
        }
      }
    }
    return profile
  }

  /// The page after this one, or nil on the last.
  public static func jobsNextPage(_ html: String) -> Int? { (try? SwiftSoup.parse(html)).flatMap { pageNumber($0, previous: false) } }

  public static func jobs(_ html: String) throws -> [JobPosting] {
    let doc = try page(html, "Job board") { $0.content.firstMatch(of: /(?i)Job Board|Job Title Employer/) != nil }
    var jobs = [JobPosting]()
    for row in (doc.one("table#listtable, table.mainlist")?.rows ?? []).dropFirst() {
      let c = row.values
      guard c.count >= 10, !c[2].isEmpty || !c[3].isEmpty else { continue }
      let website = row.cells[7].one("a[href]")?.attribute("href") ?? c[7]
      let id = row.cells[0].one("a[href]")?.attribute("href").firstMatch(of: /(?i)\brrn=(\d+)/).map { String($0.1) }
      jobs.append(.init(id: id ?? "\(c[3])|\(c[2])|\(jobs.count)", endDate: c[1], title: c[2], employer: c[3],
        jobType: c[4], preferredClass: c[5], website: website, contactName: c[8], contactEmail: c[9]))
    }
    try require(!jobs.isEmpty || !hasRecords(doc.all("table").flatMap(\.rows), isDate), "Job rows")
    return jobs
  }
}
