import InfoKit
import SwiftUI

struct AcademicsView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    LoadableList(source: model.academics, fallbackPath: "GENACADEMIC.php?P3PROG=GENACADEMIC") { status in
      let hasStanding = !status.classification.isEmpty || !status.firstDegree.isEmpty || !status.secondDegree.isEmpty
      let hasArts = status.artsRequired > 0 || status.artsAttended > 0 || !status.artsYears.isEmpty
      let hasHonors = !status.honors.isEmpty

      if !hasStanding && !hasArts && !hasHonors {
        ContentUnavailableView(
          "No Academic Status",
          systemImage: "building.columns",
          description: Text("No academic standing, arts engagement, or honors details are listed on INFO.")
        )
        .listRowBackground(Color.clear)
      } else {
        if hasStanding {
          Section("Standing & Degrees") {
            if !status.classification.isEmpty {
              LabeledContent("Classification", value: status.classification)
            }
            if !status.firstDegree.isEmpty {
              LabeledContent("First Degree", value: status.firstDegree)
            }
            if !status.secondDegree.isEmpty {
              LabeledContent("Second Degree", value: status.secondDegree)
            }
          }
        }

        if hasArts {
          Section("Arts Engagement") {
            VStack(alignment: .leading, spacing: 8) {
              HStack {
                Text("Events Attended")
                  .font(.subheadline.weight(.medium))
                Spacer()
                Text(status.artsRequired > 0 ? "\(status.artsAttended) of \(status.artsRequired)" : "\(status.artsAttended)")
                  .font(.headline.monospacedDigit())
              }
              if status.artsRequired > 0 {
                ProgressView(value: Double(min(status.artsAttended, status.artsRequired)), total: Double(status.artsRequired))
                  .tint(Color.brand)
              }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
              status.artsRequired > 0
                ? "Arts engagement: \(status.artsAttended) of \(status.artsRequired) events attended"
                : "Arts engagement: \(status.artsAttended) events attended"
            )

            ForEach(Array(status.artsYears.enumerated()), id: \.offset) { _, year in
              VStack(alignment: .leading, spacing: 6) {
                Text(year.year)
                  .font(.subheadline.weight(.semibold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), alignment: .leading)], spacing: 6) {
                  ForEach([("Music", year.music), ("Art", year.art), ("Theater", year.theater), ("Survey", year.survey)].filter { !$0.1.isEmpty }, id: \.0) {
                    artsMetric($0.0, $0.1)
                  }
                }
              }
              .padding(.vertical, 2)
              .accessibilityElement(children: .combine)
            }
          }
        }

        if hasHonors {
          Section("Honors Events") {
            ForEach(Array(status.honors.enumerated()), id: \.offset) { _, item in
              VStack(alignment: .leading, spacing: 3) {
                Text(item.semester)
                  .font(.subheadline.weight(.semibold))
                Text(item.summary)
                  .font(.subheadline)
                  .foregroundStyle(.secondary)
              }
              .padding(.vertical, 2)
            }
          }
        }
      }
    }
    .navigationTitle("Arts and honors")
    .navigationBarTitleDisplayMode(.inline)
  }

  private func artsMetric(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(label)
        .font(.caption)
        .foregroundStyle(.secondary)
      HStack(spacing: 4) {
        if value == "Done" { Image(systemName: "checkmark").foregroundStyle(.brand).accessibilityHidden(true) }
        Text(value).foregroundStyle(value == "Not yet" ? .secondary : .primary)
      }
      .font(.subheadline.weight(.medium))
    }
  }
}
