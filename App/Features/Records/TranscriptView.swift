import Charts
import InfoKit
import SwiftUI

struct TranscriptView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    LoadableList(source: model.transcript, fallbackPath: "STTRANS.php?P3PROG=STU_STTRANS") { terms in
      if terms.isEmpty {
        ContentUnavailableView(
          "No Transcript Records",
          systemImage: "scroll",
          description: Text("No transcript terms are listed on INFO.")
        )
        .listRowBackground(Color.clear)
      } else {
        let obuTerms = terms.filter { !$0.courses.allSatisfy(\.isTransfer) }
        let transferTerms = terms.filter { !$0.courses.isEmpty && $0.courses.allSatisfy(\.isTransfer) }
        let gradedTerms = obuTerms.filter { $0.semesterTotals.attempted > 0 }

        if let latest = terms.last {
          summarySection(latest)
        }

        if gradedTerms.count >= 2 {
          chartSection(gradedTerms)
        }

        ForEach(Array(obuTerms.reversed())) { term in
          obuTermSection(term)
        }

        if !transferTerms.isEmpty {
          Section {
            ForEach(Array(transferTerms.reversed())) { term in
              transferTermGroup(term)
            }
          } header: {
            Text("Transfer Credit")
          }
        }
      }
    }
    .navigationTitle("Transcript")
    .navigationBarTitleDisplayMode(.inline)
  }

  private func summarySection(_ latest: TranscriptTerm) -> some View {
    Section("Cumulative Summary") {
      LabeledContent("Cumulative GPA") {
        Text(gpaText(latest.cumulativeTotals.gpa))
          .font(.title3.weight(.semibold).monospacedDigit())
      }
      LabeledContent("Cumulative Hours Earned") {
        Text(latest.cumulativeTotals.earned.hoursText)
          .monospacedDigit()
      }
      if latest.obuTotals.attempted > 0 || latest.obuTotals.earned > 0 {
        LabeledContent("OBU GPA") {
          Text(gpaText(latest.obuTotals.gpa))
            .monospacedDigit()
        }
        LabeledContent("OBU Hours Earned") {
          Text(latest.obuTotals.earned.hoursText)
            .monospacedDigit()
        }
      }
      if latest.chapelCredits > 0 {
        LabeledContent("Cumulative Chapel Credits") {
          Text(latest.chapelCredits.hoursText)
            .monospacedDigit()
        }
      }
    }
  }

  private func chartSection(_ gradedTerms: [TranscriptTerm]) -> some View {
    let minGPA = gradedTerms.map(\.semesterTotals.gpa).min() ?? 0
    let yLower = max(0, min(floor(minGPA * 2) / 2, 3.0))

    return Section("Term GPA Trend") {
      Chart(gradedTerms) { term in
        LineMark(
          x: .value("Term", shortTermLabel(term.semester)),
          y: .value("GPA", term.semesterTotals.gpa)
        )
        .foregroundStyle(Color.brand)
        .interpolationMethod(.catmullRom)

        PointMark(
          x: .value("Term", shortTermLabel(term.semester)),
          y: .value("GPA", term.semesterTotals.gpa)
        )
        .foregroundStyle(Color.brand)
        .annotation(position: .top, spacing: 4) {
          Text(String(format: "%.2f", term.semesterTotals.gpa))
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
        }
      }
      .chartYScale(domain: yLower...4.15)
      .chartYAxis {
        AxisMarks(position: .leading, values: stride(from: yLower, through: 4.0, by: 0.5).map { $0 })
      }
      .frame(height: 150)
      .padding(.vertical, 6)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(chartAccessibilityLabel(gradedTerms))
    }
  }

  private func obuTermSection(_ term: TranscriptTerm) -> some View {
    let regularCourses = term.courses.filter { !$0.isTransfer }
    let transferCourses = term.courses.filter(\.isTransfer)

    return Section {
      ForEach(Array(regularCourses.enumerated()), id: \.offset) { _, course in
        courseRow(course)
      }

      if !transferCourses.isEmpty {
        Text("Transfer Credit")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(.secondary)
        ForEach(Array(transferCourses.enumerated()), id: \.offset) { _, course in
          courseRow(course)
        }
      }

      if term.semesterTotals.attempted > 0 || term.semesterTotals.earned > 0 {
        HStack {
          Text("Term Totals")
            .font(.footnote.weight(.medium))
            .foregroundStyle(.secondary)
          Spacer()
          Text("\(term.semesterTotals.earned.hoursText) earned · GPA \(gpaText(term.semesterTotals.gpa))")
            .font(.footnote.monospacedDigit())
            .foregroundStyle(.secondary)
        }
      }
    } header: {
      VStack(alignment: .leading, spacing: 2) {
        Text(term.semester)
        if !term.institution.isEmpty && !term.institution.localizedCaseInsensitiveContains("ouachita") {
          Text(term.institution)
            .font(.caption)
            .textCase(nil)
        }
      }
    } footer: {
      if !term.note.isEmpty {
        Text(term.note)
      }
    }
  }

  @ViewBuilder
  private func transferTermGroup(_ term: TranscriptTerm) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(term.institution.isEmpty ? "Transfer Institution" : term.institution)
        .font(.subheadline.weight(.semibold))
      Text(term.semester)
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
    .padding(.top, 2)

    ForEach(Array(term.courses.enumerated()), id: \.offset) { _, course in
      courseRow(course)
    }

    if term.semesterTotals.earned > 0 {
      HStack {
        Text("Transfer Hours")
          .font(.footnote)
          .foregroundStyle(.secondary)
        Spacer()
        Text("\(term.semesterTotals.earned.hoursText) earned")
          .font(.footnote.monospacedDigit())
          .foregroundStyle(.secondary)
      }
    }
  }

  private func courseRow(_ course: TranscriptCourse) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(course.code)
            .font(.subheadline.weight(.semibold))
          if course.isTransfer {
            Text("Transfer")
              .font(.caption2.weight(.medium))
              .padding(.horizontal, 6)
              .padding(.vertical, 2)
              .background(Color(.tertiarySystemFill), in: Capsule())
              .foregroundStyle(.secondary)
          }
        }
        if !course.title.isEmpty {
          Text(course.title)
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
      }

      Spacer(minLength: 8)

      VStack(alignment: .trailing, spacing: 2) {
        Text(course.grade.isEmpty ? "—" : course.grade)
          .font(.headline.monospaced())
        Text("\(course.earned > 0 ? course.earned.hoursText : course.attempted.hoursText) cr")
          .font(.caption.monospacedDigit())
          .foregroundStyle(.secondary)
      }
    }
    .padding(.vertical, 2)
    .accessibilityElement(children: .combine)
  }

  private func shortTermLabel(_ semester: String) -> String {
    semester
      .replacingOccurrences(of: "Spring ", with: "Sp '")
      .replacingOccurrences(of: "Fall ", with: "Fa '")
      .replacingOccurrences(of: "Summer ", with: "Su '")
      .replacingOccurrences(of: "'20", with: "'")
  }

  private func chartAccessibilityLabel(_ terms: [TranscriptTerm]) -> String {
    let summary = terms.map { "\($0.semester): \(String(format: "%.2f", $0.semesterTotals.gpa))" }.joined(separator: ", ")
    return "Term GPA trend across \(terms.count) terms: \(summary)"
  }

  private func gpaText(_ value: Double) -> String {
    String(format: "%.3f", value)
  }
}
