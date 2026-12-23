import Foundation
import InfoKit
import Observation

/// Stores starred course section IDs locally on this device, keyed by semester code.
/// Saving sections is only for comparison and does not register for classes.
@Observable final class SavedSectionsStore {
  static let shared = SavedSectionsStore()

  private let defaults: UserDefaults
  private let storageKey = "courses.savedSectionsBySemester.v1"
  private(set) var bySemester: [String: Set<String>]

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    if let data = defaults.data(forKey: storageKey),
       let decoded = try? JSONDecoder().decode([String: [String]].self, from: data) {
      bySemester = decoded.mapValues { Set($0) }
    } else {
      bySemester = [:]
    }
  }

  func savedIDs(for semester: String) -> Set<String> {
    guard !semester.isEmpty else { return [] }
    return bySemester[semester] ?? []
  }

  func isSaved(_ offeringID: String, semester: String) -> Bool {
    savedIDs(for: semester).contains(offeringID)
  }

  func toggle(_ offeringID: String, semester: String) {
    guard !semester.isEmpty else { return }
    var set = bySemester[semester] ?? []
    if set.contains(offeringID) {
      set.remove(offeringID)
    } else {
      set.insert(offeringID)
    }
    if set.isEmpty {
      bySemester.removeValue(forKey: semester)
    } else {
      bySemester[semester] = set
    }
    persist()
  }

  func clear(semester: String) {
    guard !semester.isEmpty else { return }
    bySemester.removeValue(forKey: semester)
    persist()
  }

  private func persist() {
    let encoded = bySemester.mapValues { Array($0).sorted() }
    if let data = try? JSONEncoder().encode(encoded) {
      defaults.set(data, forKey: storageKey)
    }
  }
}

enum CourseConflictHelper {
  /// Returns the student's scheduled courses for the semester matching `semesterLabel` (e.g. "Fall 2026").
  static func scheduledCourses(in schedules: [SemesterSchedule]?, forSemesterLabel label: String) -> [ScheduledCourse] {
    let target = normalizedSemester(label)
    guard !target.isEmpty, let schedules else { return [] }
    return schedules
      .filter { normalizedSemester($0.semester) == target }
      .flatMap(\.courses)
  }

  static func scheduleConflicts(for offering: CourseOffering, against scheduled: [ScheduledCourse]) -> [ScheduledCourse] {
    scheduled.filter { ScheduleLogic.conflicts(offering.meeting, $0.meeting) }
  }

  static func savedConflicts(for offering: CourseOffering, among saved: [CourseOffering]) -> [CourseOffering] {
    saved.filter { $0.id != offering.id && ScheduleLogic.conflicts(offering.meeting, $0.meeting) }
  }

  private static func normalizedSemester(_ text: String) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
  }
}

enum SeatStatus {
  case open(Int)
  case low(Int)
  case openUnknownMax
  case full

  init(_ offering: CourseOffering) {
    if offering.isFull {
      self = .full
    } else if offering.maxSeats <= 0 {
      self = .openUnknownMax
    } else {
      let left = offering.openSeats
      if left <= 0 {
        self = .full
      } else if left <= 3 {
        self = .low(left)
      } else {
        self = .open(left)
      }
    }
  }

  var text: String {
    switch self {
    case .open(let n), .low(let n): "\(n) left"
    case .openUnknownMax: "Open"
    case .full: "Full"
    }
  }

  var accessibilityText: String {
    switch self {
    case .open(let n), .low(let n): n == 1 ? "1 seat left" : "\(n) seats left"
    case .openUnknownMax: "Open seats"
    case .full: "Class full"
    }
  }

  var systemImage: String {
    switch self {
    case .open, .openUnknownMax: "checkmark.circle.fill"
    case .low: "exclamationmark.circle.fill"
    case .full: "xmark.circle.fill"
    }
  }
}
