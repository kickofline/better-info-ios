import Foundation
import SwiftSoup

public enum ParseError: Error, Sendable, Equatable {
  /// Not the page that was asked for.
  case unexpectedPage(String)
  /// The right page, but something on it moved.
  case unreadable(String)
}

extension String {
  var clean: String { split(whereSeparator: \.isWhitespace).joined(separator: " ") }
  var nonempty: String? { isEmpty ? nil : self }
  var number: String { hasSuffix(".0") ? String(dropLast(2)) : self }
  var credits: Double {
    guard let m = firstMatch(of: /^([0-9]{3,4})(\.5|\.0)?$/) else { return 0 }
    return m.2 == ".5" ? 0.5 : Double(m.1.suffix(1)) ?? 0
  }
  var money: Decimal {
    let value = filter { !$0.isWhitespace && !"$,()".contains($0) }
    let amount = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")) ?? 0
    return contains("(") && amount > 0 ? -amount : amount
  }
  var numeric: Double { Double(self) ?? Double(money.description) ?? 0 }
  var semester: Bool { firstMatch(of: /(?i)^(Fall|Spring|Summer|Winter) \d{4}/) != nil }
}

extension Element {
  func all(_ query: String) -> [Element] { (try? select(query).array()) ?? [] }
  func one(_ query: String) -> Element? { all(query).first }
  func attribute(_ key: String) -> String { (try? attr(key)) ?? "" }
  var content: String { (try? text().clean) ?? "" }
  var kids: [Element] { children().array() }
  var rows: [Element] {
    kids.flatMap { child -> [Element] in
      switch child.tagName() {
      case "tr": [child]
      case "tbody", "thead", "tfoot": child.kids.filter { $0.tagName() == "tr" }
      default: []
      }
    }
  }
  var cells: [Element] { kids.filter { ["td", "th"].contains($0.tagName()) } }
  var values: [String] { cells.map(\.content) }
  var validation: String? {
    all(".error, #error, .errors, .errmsg, #errmsg, .errormsg, #errormsg, .errorMessage, .alert-danger, .validation-error, [role=alert]")
      .first { !$0.hasAttr("hidden") && !$0.hasClass("nondisp") && !$0.content.isEmpty }?.content
  }
}

public enum InfoParser {
  private static func login(_ doc: Document) -> Bool {
    if doc.one("title")?.content.lowercased() == "login - info" { return true }
    return doc.all("form").contains {
      $0.attribute("action").lowercased().contains("p3login.php") &&
      $0.one("input[name=PASSWD], input[type=password]") != nil
    }
  }

  /// True when INFO answered as if nobody is signed in. Besides the login page itself, most pages return only a script
  /// that reopens `index.php`, and the course listing redirects to its public frame.
  public static func isSignedOut(_ html: String, url: URL?) -> Bool {
    if let url, url.path().lowercased().hasSuffix("/publiciframe.php") { return true }
    let start = html.prefix(600).lowercased()
    if start.contains("window.open"), start.contains("/info/p3/index.php"), start.contains("_top") { return true }
    return isLoginPage(html)
  }
  public static func isLoginPage(_ html: String) -> Bool {
    (try? login(SwiftSoup.parse(html))) ?? false
  }

  public static func loginMessage(_ html: String) -> String? {
    guard let doc = try? SwiftSoup.parse(html), login(doc) else { return nil }
    return doc.validation
  }

  static func page(_ html: String, _ name: String, matches: (Document) -> Bool) throws -> Document {
    guard let doc = try? SwiftSoup.parse(html), !login(doc),
          doc.one("title")?.content.lowercased().hasPrefix("just a moment") != true,
          name == "Menu" || doc.one("#menu") == nil,
          matches(doc) else { throw ParseError.unexpectedPage(name) }
    return doc
  }

  public static func menu(_ html: String) throws -> PortalMenu {
    let doc = try page(html, "Menu") { $0.one("#menu") != nil }
    var group = "General", items = [MenuItem]()
    for li in doc.all("#menu li") where !li.hasClass("mm-noresultsmsg") {
      guard let a = li.kids.first(where: { $0.tagName() == "a" }) ?? li.one("a[target=I-WORK]"),
            let href = a.attribute("href").nonempty, !li.hasClass("mm-divider"), !li.hasClass("Label") else {
        if !["", "Menu", "No results found."].contains(li.content) { group = li.content }
        continue
      }
      guard !href.hasPrefix("#"), let title = a.content.nonempty,
            let url = URL(string: href, relativeTo: URL(string: "https://info.obu.edu/info/p3/")),
            url.host?.lowercased() == "info.obu.edu", url.scheme == "https",
            let parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { continue }
      let path = parts.percentEncodedPath + (parts.percentEncodedQuery.map { "?" + $0 } ?? "")
      if !items.contains(where: { $0.href == path && $0.title == title }) {
        items.append(.init(title: title, href: path, group: group))
      }
    }
    return .init(studentName: doc.one(".StudentIDForm")?.content ?? "", items: items)
  }
}
