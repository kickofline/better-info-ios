import InfoKit
import SwiftUI

struct DegreePlanView: View {
  let summary: DegreePlanSummary
  @Environment(AppModel.self) private var model
  @State private var grouping: Grouping = .requirement

  private enum Grouping: String, CaseIterable, Identifiable {
    case requirement = "By Requirement"
    case semester = "By Semester"
    var id: Self { self }
  }

  var body: some View {
    LoadableList(source: model.plan(summary.id), fallbackPath: "DPLAN.php?SMTRCK=\(summary.id)") { plan in
      progressSection(plan)

      Section {
        Picker("Group Courses", selection: $grouping) {
          ForEach(Grouping.allCases) { mode in
            Text(mode.rawValue).tag(mode)
          }
        }
        .pickerStyle(.segmented)
        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
        .listRowBackground(Color.clear)
      }

      if plan.courses.isEmpty {
        ContentUnavailableView(
          "No Courses Listed",
          systemImage: "list.bullet.rectangle",
          description: Text("This degree plan does not list any courses yet.")
        )
        .listRowBackground(Color.clear)
      } else {
        switch grouping {
        case .requirement:
          ForEach(requirementGroups(for: plan), id: \.title) { group in
            Section(group.title) {
              ForEach(group.courses) { course in
                courseRow(course, showTerm: true)
              }
            }
          }
        case .semester:
          ForEach(semesterGroups(for: plan), id: \.title) { group in
            Section {
              ForEach(group.courses) { course in
                courseRow(course, showTerm: false)
              }
            } header: {
              HStack {
                Text(group.title)
                Spacer()
                let totalHours = group.courses.reduce(0) { $0 + $1.hours }
                if totalHours > 0 {
                  Text("\(totalHours.hoursText) cr")
                    .font(.caption.monospacedDigit())
                    .textCase(nil)
                }
              }
            }
          }
        }
      }

      overviewSection(plan)
    }
    .navigationTitle(summary.major.isEmpty ? (summary.degree.isEmpty ? "Degree Plan" : summary.degree) : summary.major)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        NavigationLink(value: Route.web(title: "Edit on INFO", path: "DPLAN.php?SMTRCK=\(summary.id)")) {
          Label("Edit on INFO", systemImage: "safari")
        }
      }
    }
  }

  private func overviewSection(_ plan: DegreePlan) -> some View {
    Section("Plan Details") {
      if !plan.degree.isEmpty {
        LabeledContent("Degree", value: plan.degree)
      }
      if !plan.major.isEmpty {
        LabeledContent("Major", value: plan.major)
      }
      if !plan.minor.isEmpty {
        LabeledContent("Minor", value: plan.minor)
      }
      if !plan.catalogYear.isEmpty {
        LabeledContent("Catalog Year", value: plan.catalogYear)
      }
      if !plan.plannedGraduation.isEmpty {
        LabeledContent("Planned Graduation", value: plan.plannedGraduation)
      }
      if !plan.advisor.isEmpty {
        LabeledContent("Advisor", value: plan.advisor)
      }
      if !plan.dateDeclared.isEmpty {
        LabeledContent("Date Declared", value: plan.dateDeclared)
      }
    }
  }

  private func progressSection(_ plan: DegreePlan) -> some View {
    let counts = statusCounts(in: plan.courses)

    return Section {
      ForEach(counts, id: \.status) { entry in
        LabeledContent(entry.status.displayName) {
          Text("\(entry.count) \(entry.count == 1 ? "course" : "courses") · \(entry.hours.hoursText) cr")
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)
        }
      }
    } header: {
      Text("Progress")
    } footer: {
      Text("To change your plan, open it on INFO with the button at the top.")
    }
  }

  private func courseRow(_ course: DegreePlanCourse, showTerm: Bool) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(course.code)
          .font(.subheadline.weight(.semibold))
        Spacer()
        if !course.grade.isEmpty {
          Text(course.grade)
            .font(.subheadline.weight(.semibold).monospaced())
        }
        if course.hours > 0 {
          Text("\(course.hours.hoursText) cr")
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
      }

      if !course.title.isEmpty && course.title != course.code {
        Text(course.title)
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }

      HStack(spacing: 8) {
        Text(course.status.displayName)
          .font(.caption.weight(.medium))
          .padding(.horizontal, 7)
          .padding(.vertical, 2)
          .background(course.status.tint.opacity(0.14), in: Capsule())
          .foregroundStyle(course.status.tint)

        if showTerm && !course.term.isEmpty {
          Text(course.term)
            .font(.caption)
            .foregroundStyle(.secondary)
        } else if !showTerm && !course.section.isEmpty {
          Text(course.section)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }

      if let transfer = course.transferSource, !transfer.isEmpty {
        Label(transfer, systemImage: "arrow.left.arrow.right")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }

      ForEach(Array(course.notes.enumerated()), id: \.offset) { _, note in
        Text(note)
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
    }
    .padding(.vertical, 2)
  }

  private struct CourseGroup {
    let title: String
    let courses: [DegreePlanCourse]
  }

  private struct StatusCount {
    let status: DegreePlanCourse.Status
    let count: Int
    let hours: Double
  }

  private func statusCounts(in courses: [DegreePlanCourse]) -> [StatusCount] {
    DegreePlanCourse.Status.allCases.compactMap { status in
      let matching = courses.filter { $0.status == status }
      guard !matching.isEmpty else { return nil }
      return StatusCount(status: status, count: matching.count, hours: matching.reduce(0) { $0 + $1.hours })
    }
  }

  private func requirementGroups(for plan: DegreePlan) -> [CourseGroup] {
    var order = plan.sections
    for course in plan.courses where !order.contains(course.section) {
      order.append(course.section)
    }
    return order.compactMap { section in
      let matching = plan.courses.filter { $0.section == section }
      guard !matching.isEmpty else { return nil }
      return CourseGroup(title: section.isEmpty ? "General" : section, courses: matching)
    }
  }

  private func semesterGroups(for plan: DegreePlan) -> [CourseGroup] {
    var buckets: [String: [DegreePlanCourse]] = [:]
    for course in plan.courses {
      let key = course.term.trimmingCharacters(in: .whitespacesAndNewlines)
      buckets[key, default: []].append(course)
    }
    let sortedKeys = buckets.keys.sorted { lhs, rhs in
      if lhs.isEmpty != rhs.isEmpty { return !lhs.isEmpty }
      let a = termSortKey(lhs)
      let b = termSortKey(rhs)
      if a != b { return a < b }
      return lhs < rhs
    }
    return sortedKeys.compactMap { key in
      guard let courses = buckets[key], !courses.isEmpty else { return nil }
      return CourseGroup(title: key.isEmpty ? "Unscheduled" : key, courses: courses)
    }
  }

  private func termSortKey(_ term: String) -> (Int, Int) {
    let lower = term.lowercased()
    let year = term.firstMatch(of: /\b(19|20)\d{2}\b/).flatMap { Int($0.0) } ?? Int.max
    let season: Int
    if lower.contains("winter") || lower.contains("jan") { season = 1 }
    else if lower.contains("spring") { season = 2 }
    else if lower.contains("may") { season = 3 }
    else if lower.contains("summer") { season = 4 }
    else if lower.contains("fall") { season = 5 }
    else { season = 6 }
    return (year, season)
  }
}

private extension DegreePlanCourse.Status {
  var displayName: String {
    switch self {
    case .completed: "Completed"
    case .transfer: "Transfer"
    case .inProgress: "In Progress"
    case .planned: "Planned"
    case .notRequired: "Not Required"
    case .unplaced: "Unplaced"
    }
  }

  var tint: Color {
    switch self {
    case .completed: .green
    case .transfer: .teal
    case .inProgress: .brand
    case .planned: .secondary
    case .notRequired: .secondary
    case .unplaced: .orange
    }
  }
}
