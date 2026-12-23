import Foundation
import InfoKit
import Observation

/// Tells stu.exposed when INFO changes a page and the app can't read it any more, so it can be fixed.
/// A report has the page's name, what wasn't found, the app and iOS versions, and the size of the page's tables.
/// It never has the page itself, a username, or anything else about the student.
@Observable final class Reports {
  static let shared = Reports()

  var isOn: Bool { didSet { UserDefaults.standard.set(!isOn, forKey: "reports.off") } }
  /// Where reports go. Development builds send them to the mock.
  @ObservationIgnored var base = DiningStore.live

  private init() { isOn = !UserDefaults.standard.bool(forKey: "reports.off") }

  func watch<T>(_ page: String, _ html: String, _ parser: (String) throws -> T) throws -> T {
    do { return try parser(html) } catch let error as ParseError {
      send(page, error.problem, layout: InfoParser.layout(of: html))
      throw error
    }
  }

  /// Sends each problem once a day at most. Never retries.
  func send(_ page: String, _ problem: String, layout: String) {
    let version = Self.version, key = "\(page)|\(problem)|\(version)", now = Date.now.timeIntervalSince1970
    var sent = (UserDefaults.standard.dictionary(forKey: "reports.sent") as? [String: Double] ?? [:]).filter { $0.value > now - 86_400 }
    guard isOn, sent[key] == nil else { return }
    sent[key] = now
    UserDefaults.standard.set(sent, forKey: "reports.sent")
    var request = URLRequest(url: base.appending(path: "api/app/reports"))
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.timeoutInterval = 15
    let ios = ProcessInfo.processInfo.operatingSystemVersion
    request.httpBody = try? JSONEncoder().encode(["page": page, "problem": problem, "app": version, "ios": "\(ios.majorVersion).\(ios.minorVersion)",
      "layout": layout.filter { $0.isASCII && ($0.isLetter || $0.isNumber || " :;,#/&-".contains($0)) }])
    Task { _ = try? await DiningLink.session.data(for: request) }
  }

  private static var version: String {
    let info = Bundle.main.infoDictionary
    return "\(info?["CFBundleShortVersionString"] as? String ?? "0") (\(info?["CFBundleVersion"] as? String ?? "0"))"
  }
}
