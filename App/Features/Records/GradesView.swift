import InfoKit
import SwiftUI

struct GradesView: View {
  @Environment(AppModel.self) private var model
  @State private var picked: [String: String] = [:]

  private static let letterGrades = ["A", "B", "C", "D", "F"]

  private var isHypothetical: Bool { !picked.isEmpty }
  private var latestTranscriptTerm: TranscriptTerm? { model.transcript.value?.last }

  var body: some View {
    LoadableList(source: model.grades, fallbackPath: "GRADES.php?P3PROG=GRADES") { grades in
      if grades.rows.isEmpty {
        ContentUnavailableView(
          "No Grades Posted",
          systemImage: "doc.text",
          description: Text(grades.notice.isEmpty ? "No current term grades are listed on INFO." : grades.notice)
        )
        .listRowBackground(Color.clear)
      } else {
        offer
        projectionSection(rows: grades.rows)

        Section {
          ForEach(grades.rows) { row in
            gradeRow(row)
          }
        } header: {
          Text(grades.semester.isEmpty ? "Current Term" : grades.semester)
        } footer: {
          if !grades.notice.isEmpty {
            Text(grades.notice)
          }
        }
      }
    }
    .navigationTitle("Grades")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if isHypothetical {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Reset") {
            withAnimation(.easeInOut(duration: 0.2)) { picked.removeAll() }
          }
        }
      }
    }
    .task { await model.transcript.load() }
  }

  /// While finals are still coming in, and only until it's turned on.
  @ViewBuilder private var offer: some View {
    if model.isPostingGrades, model.grades.value != nil, !Alerts.shared.tellsGrades {
      Section {
        Button("Notify Me About Final Grades", systemImage: "bell") { Task { await Alerts.shared.setTellsGrades(true) } }
      } footer: { Text("You'll hear when a grade posts, not what it is.") }
    }
  }

  @ViewBuilder
  private func projectionSection(rows: [GradeRow]) -> some View {
    let projection = GPA.project(rows: rows, picked: picked, latest: latestTranscriptTerm)
    let hasAnyGrades = projection.termHours > 0

    Section {
      if isHypothetical {
        HStack(spacing: 8) {
          Image(systemName: "slider.horizontal.3")
            .foregroundStyle(Color.brand)
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 2) {
            Text("What-If Estimate")
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(Color.brand)
            Text("Hypothetical GPA using your selected grades.")
              .font(.footnote)
              .foregroundStyle(.secondary)
          }
          Spacer()
          Button("Reset") {
            withAnimation(.easeInOut(duration: 0.2)) { picked.removeAll() }
          }
          .buttonStyle(.bordered)
          .controlSize(.small)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
      }

      if hasAnyGrades {
        LabeledContent(isHypothetical ? "Estimated Term GPA" : "Term GPA") {
          Text(gpaText(projection.termGPA))
            .font(.headline.monospacedDigit())
            .foregroundStyle(isHypothetical ? Color.brand : .primary)
        }
        LabeledContent("Graded Hours") {
          Text(projection.termHours.hoursText)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        if latestTranscriptTerm != nil {
          LabeledContent(isHypothetical ? "Estimated OBU GPA" : "Projected OBU GPA") {
            Text(gpaText(projection.obuGPA))
              .font(.body.weight(.medium).monospacedDigit())
              .foregroundStyle(isHypothetical ? Color.brand : .primary)
          }
          LabeledContent(isHypothetical ? "Estimated Cumulative GPA" : "Projected Cumulative GPA") {
            Text(gpaText(projection.cumulativeGPA))
              .font(.body.weight(.medium).monospacedDigit())
              .foregroundStyle(isHypothetical ? Color.brand : .primary)
          }
        } else if model.transcript.isLoading {
          LabeledContent("Cumulative GPA") {
            ProgressView()
          }
        }
      } else {
        Text("Pick a letter grade on any course below to estimate your term and cumulative GPA.")
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
    } header: {
      Text(isHypothetical ? "What-If GPA (Hypothetical)" : "What-If GPA Calculator")
    }
  }

  @ViewBuilder
  private func gradeRow(_ row: GradeRow) -> some View {
    let selected = picked[row.id]
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(row.title.isEmpty ? row.code : row.title)
          .font(.headline)
        Spacer()
        if row.credits > 0 {
          whatIfMenu(for: row, selected: selected)
        }
      }

      if !row.title.isEmpty {
        Text(row.credits > 0 ? "\(row.code) · \(row.credits.hoursText) cr" : row.code)
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }

      HStack(spacing: 16) {
        gradeValueLabel("Midterm", value: row.midterm)
        gradeValueLabel("Final", value: row.final)
        Spacer()
        if !row.instructor.isEmpty {
          Text(row.instructor)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }
    }
    .padding(.vertical, 2)
  }

  @ViewBuilder
  private func whatIfMenu(for row: GradeRow, selected: String?) -> some View {
    Menu {
      Button {
        picked.removeValue(forKey: row.id)
      } label: {
        Label(row.final.isEmpty ? "Clear What-If" : "Use Posted (\(row.final))", systemImage: selected == nil ? "checkmark" : "")
      }
      Divider()
      ForEach(Self.letterGrades, id: \.self) { letter in
        Button {
          picked[row.id] = letter
        } label: {
          if selected == letter {
            Label(letter, systemImage: "checkmark")
          } else {
            Text(letter)
          }
        }
      }
    } label: {
      HStack(spacing: 4) {
        Text(selected.map { "What-If: \($0)" } ?? "What-If")
          .font(.footnote.weight(.medium))
        Image(systemName: "chevron.up.chevron.down")
          .font(.caption2)
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 4)
      .background(
        selected != nil ? Color.brand.opacity(0.15) : Color(.tertiarySystemFill),
        in: Capsule()
      )
      .foregroundStyle(selected != nil ? Color.brand : .secondary)
    }
    .accessibilityLabel(selected.map { "What-if grade for \(row.code): \($0)" } ?? "Pick what-if grade for \(row.code)")
  }

  private func gradeValueLabel(_ title: String, value: String) -> some View {
    HStack(spacing: 4) {
      Text(title)
        .font(.footnote)
        .foregroundStyle(.secondary)
      Text(value.isEmpty ? "—" : value)
        .font(.subheadline.weight(.semibold).monospaced())
        .foregroundStyle(value.isEmpty ? .secondary : .primary)
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(title) grade: \(value.isEmpty ? "not posted" : value)")
  }

  private func gpaText(_ value: Double) -> String {
    String(format: "%.3f", value)
  }
}
