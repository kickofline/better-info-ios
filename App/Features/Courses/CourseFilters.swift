import Foundation
import InfoKit
import SwiftUI

nonisolated enum CourseTimeOfDay: String, CaseIterable, Identifiable, Sendable {
  case any
  case morning
  case afternoon

  var id: String { rawValue }

  var label: String {
    switch self {
    case .any: "Any Time"
    case .morning: "Morning"
    case .afternoon: "Afternoon"
    }
  }

  var detailLabel: String {
    switch self {
    case .any: "Any Time"
    case .morning: "Morning (before 12 PM)"
    case .afternoon: "Afternoon (12 PM and later)"
    }
  }

  func matches(_ meeting: Meeting) -> Bool {
    guard self != .any else { return true }
    guard let start = meeting.startMinute else { return false }
    switch self {
    case .any: return true
    case .morning: return start < 12 * 60
    case .afternoon: return start >= 12 * 60
    }
  }
}

nonisolated struct CourseFilters: Equatable, Sendable {
  var savedOnly = false
  var openSeatsOnly = false
  var fitsSchedule = false
  var days: Set<DayCode> = []
  var timeOfDay: CourseTimeOfDay = .any
  var department: String? = nil
  var level: Int? = nil
  var credits: Double? = nil

  var activeCount: Int {
    var count = 0
    if savedOnly { count += 1 }
    if openSeatsOnly { count += 1 }
    if fitsSchedule { count += 1 }
    if !days.isEmpty { count += 1 }
    if timeOfDay != .any { count += 1 }
    if department != nil { count += 1 }
    if level != nil { count += 1 }
    if credits != nil { count += 1 }
    return count
  }

  var isActive: Bool { activeCount > 0 }

  mutating func clearAll() {
    self = CourseFilters()
  }

  /// Summaries for active filter chips shown above the list.
  var activeBadges: [String] {
    var items: [String] = []
    if savedOnly { items.append("Saved") }
    if openSeatsOnly { items.append("Open seats") }
    if fitsSchedule { items.append("Fits schedule") }
    if !days.isEmpty {
      let ordered = DayCode.allCases.filter { days.contains($0) }.map(\.shortName).joined(separator: "/")
      items.append(ordered)
    }
    if timeOfDay != .any { items.append(timeOfDay.label) }
    if let department { items.append(department) }
    if let level { items.append("\(level)-level") }
    if let credits {
      let text = credits.formatted(.number.precision(.fractionLength(0...2)))
      items.append("\(text) cr")
    }
    return items
  }
}

nonisolated struct IndexedOffering: Sendable {
  let offering: CourseOffering
  let searchBlob: String
  let departmentGroup: String
  let level: Int?

  init(_ offering: CourseOffering) {
    self.offering = offering
    let group = offering.departmentName.trimmingCharacters(in: .whitespacesAndNewlines)
    self.departmentGroup = group.isEmpty ? offering.dept : group
    if let firstDigit = offering.number.first?.wholeNumberValue, firstDigit > 0 {
      self.level = firstDigit * 1000
    } else {
      self.level = nil
    }
    let parts = [
      offering.code,
      offering.dept + offering.number,
      offering.title,
      offering.instructor,
      offering.room,
      offering.seq,
      offering.dept,
      offering.departmentName
    ]
    self.searchBlob = parts.joined(separator: " ").lowercased()
  }
}

nonisolated struct DepartmentGroup: Identifiable, Sendable {
  let name: String
  let offerings: [CourseOffering]
  var id: String { name }
}

nonisolated struct CourseFilterOptions: Equatable, Sendable {
  var departments: [String] = []
  var levels: [Int] = []
  var credits: [Double] = []
}

nonisolated enum CourseFiltering {
  static func index(_ offerings: [CourseOffering]) -> ([IndexedOffering], CourseFilterOptions) {
    let indexed = offerings.map(IndexedOffering.init)
    let departments = Set(indexed.map(\.departmentGroup)).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    let levels = Set(indexed.compactMap(\.level)).sorted()
    let credits = Set(offerings.map(\.credits)).sorted()
    return (indexed, CourseFilterOptions(departments: departments, levels: levels, credits: credits))
  }

  static func apply(
    indexed: [IndexedOffering],
    query: String,
    filters: CourseFilters,
    savedIDs: Set<String>,
    scheduledCourses: [ScheduledCourse]
  ) -> [DepartmentGroup] {
    let tokens = query
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
      .split(whereSeparator: \.isWhitespace)
      .map(String.init)

    var grouped: [String: [CourseOffering]] = [:]

    for item in indexed {
      let offering = item.offering

      if filters.savedOnly && !savedIDs.contains(offering.id) { continue }
      if filters.openSeatsOnly && (offering.isFull || (offering.maxSeats > 0 && offering.openSeats <= 0)) { continue }
      if filters.fitsSchedule && !offering.meeting.isKnownToFit { continue }
      if filters.fitsSchedule && scheduledCourses.contains(where: { ScheduleLogic.conflicts(offering.meeting, $0.meeting) }) { continue }
      if !filters.days.isEmpty {
        let meetingDays = Set(offering.meeting.days)
        if meetingDays.isEmpty || !filters.days.isSubset(of: meetingDays) { continue }
      }
      if !filters.timeOfDay.matches(offering.meeting) { continue }
      if let dept = filters.department, item.departmentGroup != dept { continue }
      if let level = filters.level, item.level != level { continue }
      if let credits = filters.credits, abs(offering.credits - credits) > 0.001 { continue }

      if !tokens.isEmpty {
        var matchesAll = true
        for token in tokens {
          if !item.searchBlob.contains(token) {
            matchesAll = false
            break
          }
        }
        if !matchesAll { continue }
      }

      grouped[item.departmentGroup, default: []].append(offering)
    }

    return grouped.keys
      .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
      .map { key in
        let sortedOfferings = (grouped[key] ?? []).sorted {
          if $0.code != $1.code { return $0.code < $1.code }
          return $0.seq < $1.seq
        }
        return DepartmentGroup(name: key, offerings: sortedOfferings)
      }
  }
}

struct CourseFiltersSheet: View {
  @Binding var filters: CourseFilters
  let options: CourseFilterOptions
  let savedCount: Int
  let hasScheduleForSemester: Bool
  let semesterLabel: String
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Toggle(isOn: $filters.savedOnly) {
            Label {
              HStack {
                Text("Saved sections")
                if savedCount > 0 {
                  Text("(\(savedCount))")
                    .foregroundStyle(.secondary)
                }
              }
            } icon: {
              Image(systemName: "star.fill")
                .foregroundStyle(.brand)
            }
          }

          Toggle("Open seats only", isOn: $filters.openSeatsOnly)

          Toggle("Fits my schedule", isOn: $filters.fitsSchedule)
            .disabled(!hasScheduleForSemester && !filters.fitsSchedule)
        } footer: {
          if !hasScheduleForSemester {
            Text(semesterLabel.isEmpty
                 ? "No enrolled classes found for this semester to check conflicts."
                 : "No enrolled classes found for \(semesterLabel) to check conflicts.")
          } else if filters.fitsSchedule {
            Text("Hides sections that don't have a time yet.")
          }
        }

        Section("Meeting Days") {
          HStack(spacing: 8) {
            ForEach(DayCode.allCases, id: \.self) { day in
              let isSelected = filters.days.contains(day)
              Button {
                if isSelected {
                  filters.days.remove(day)
                } else {
                  filters.days.insert(day)
                }
              } label: {
                Text(day.shortName)
                  .font(.subheadline.weight(.medium))
                  .frame(maxWidth: .infinity)
                  .padding(.vertical, 8)
                  .background(isSelected ? Color.brand : Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
                  .foregroundStyle(isSelected ? .white : .primary)
              }
              .buttonStyle(.plain)
              .accessibilityLabel(day.shortName)
              .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
          }
          .padding(.vertical, 2)

          Picker("Time of Day", selection: $filters.timeOfDay) {
            ForEach(CourseTimeOfDay.allCases) { option in
              Text(option.detailLabel).tag(option)
            }
          }
        }

        Section("Course") {
          if !options.departments.isEmpty {
            Picker("Department", selection: $filters.department) {
              Text("All Departments").tag(String?.none)
              ForEach(options.departments, id: \.self) { dept in
                Text(dept).tag(Optional(dept))
              }
            }
          }

          if !options.levels.isEmpty {
            Picker("Level", selection: $filters.level) {
              Text("All Levels").tag(Int?.none)
              ForEach(options.levels, id: \.self) { level in
                Text("\(level)-level").tag(Optional(level))
              }
            }
          }

          if !options.credits.isEmpty {
            Picker("Credits", selection: $filters.credits) {
              Text("Any Credits").tag(Double?.none)
              ForEach(options.credits, id: \.self) { cr in
                Text("\(cr.hoursText) \(cr == 1 ? "credit" : "credits")").tag(Optional(cr))
              }
            }
          }
        }

        if filters.isActive {
          Section {
            Button("Clear All Filters", role: .destructive) {
              filters.clearAll()
            }
            .frame(maxWidth: .infinity, alignment: .center)
          }
        }
      }
      .navigationTitle("Filter Courses")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          if filters.isActive {
            Button("Clear") { filters.clearAll() }
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
            .fontWeight(.semibold)
        }
      }
    }
  }
}

private extension Meeting {
  /// False when INFO hasn't set a time yet, so the section could still clash. Online sections have no meeting to clash.
  nonisolated var isKnownToFit: Bool { (startMinute != nil && !days.isEmpty) || daysText.localizedCaseInsensitiveContains("online") }
}
