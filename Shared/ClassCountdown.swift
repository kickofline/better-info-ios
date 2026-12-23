import ActivityKit
import Foundation

/// One class or final on the Lock Screen and in the Dynamic Island: counts down to the start, then to the end.
nonisolated struct ClassAttributes: ActivityAttributes, Hashable {
  /// Nothing changes while it runs. The system draws it again when the class starts, because that's its stale date.
  struct ContentState: Codable, Hashable {}

  var title, room: String
  var start, end: Date

  static let lead: TimeInterval = 15 * 60
  var opens: Date { start.addingTimeInterval(-Self.lead) }
  /// Tells one meeting from another.
  var key: String { "\(Int(start.timeIntervalSince1970))|\(title)" }
}
