import Foundation
import WidgetKit

/// What stu.exposed answers for a connected phone.
nonisolated struct DiningReport: Codable, Equatable, Sendable {
  enum Status: String, Codable, Sendable { case waiting, loading, ready, error, disconnected }
  struct Flex: Codable, Equatable, Sendable {
    var balance, started_with, spent: Double
    var end: String?
    var days_left: Int?
    var per_week, pace_per_week, projected_left: Double?
    var runs_out, ran_out: String?
    /// This week's even share of what was left on Sunday, and what's been spent since. Nil between semesters.
    var week_budget, week_spent: Double?
    /// Below zero once the week's share is spent.
    var weekLeft: Double? { week_budget.flatMap { budget in week_spent.map { budget - $0 } } }
    var weekShare: Double { week_budget.flatMap { $0 > 0 ? min(max((weekLeft ?? 0) / $0, 0), 1) : nil } ?? 0 }
    /// "$14.20 left this week"
    var weekText: String? {
      weekLeft.map { $0 < 0 ? "\((-$0).formatted(.currency(code: "USD"))) over this week" : "\($0.formatted(.currency(code: "USD"))) left this week" }
    }
    var share: Double { started_with > 0 ? min(max(balance / started_with, 0), 1) : 0 }
  }
  struct Meals: Codable, Equatable, Sendable { var name: String; var left: Int; var weekly: Bool }
  struct Event: Codable, Equatable, Sendable { var at, place: String; var amount: Double?; var items: [String] }
  struct Dining: Codable, Equatable, Sendable {
    var flex: Flex?
    var meals: [Meals]
    var recent: [Event]
    /// "Fall 2026", and whether it's over. The server keeps showing it until the next one starts.
    var semester: String?
    var ended: Bool?
    var isOver: Bool { ended ?? false }
    /// The university takes the plan off the account after finals, or leaves it at zero.
    var hasPlan: Bool { !meals.isEmpty || (flex.map { $0.balance > 0 || $0.started_with > 0 } ?? false) }
  }

  var status: Status
  var error: String?
  var updated: Double?
  var guest_email: String?
  var dining: Dining?

  var updatedAt: Date? { updated.map(Date.init(timeIntervalSince1970:)) }
  /// "Fall 2026, as of Nov 24", once that semester is over. The last read can be from weeks before it ended.
  var overText: String? {
    guard let dining, dining.isOver else { return nil }
    let date = updatedAt.map { ", as of \($0.formatted(.dateTime.month(.abbreviated).day()))" } ?? ""
    return (dining.semester ?? "Last semester") + date
  }
}

/// This phone's connection to stu.exposed. The token reads dining and nothing else.
nonisolated struct DiningLink: Codable, Equatable, Sendable {
  var token: String
  var base: URL
  var report: DiningReport?

  /// The current numbers. `refresh` also has the server read Flex Bucks again.
  /// Returns nil when the server no longer knows this phone.
  func fetch(refresh: Bool) async throws -> DiningReport? {
    var request = URLRequest(url: base.appending(path: "api/app/dining").appending(queryItems: refresh ? [.init(name: "refresh", value: "1")] : []))
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    request.timeoutInterval = 20
    let (data, response) = try await Self.session.data(for: request)
    switch (response as? HTTPURLResponse)?.statusCode {
    case 200: return try JSONDecoder().decode(DiningReport.self, from: data)
    case 401: return nil
    default: throw URLError(.badServerResponse)
    }
  }

  static let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.httpShouldSetCookies = false
    return URLSession(configuration: config)
  }()
}

nonisolated enum WidgetRefresh {
  static func dining() { for kind in ["flex", "flexweek"] { WidgetCenter.shared.reloadTimelines(ofKind: kind) } }
}
