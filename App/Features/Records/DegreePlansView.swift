import InfoKit
import SwiftUI

struct DegreePlansView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    LoadableList(source: model.plans, fallbackPath: "DPLIST.php?P3PROG=STU_DPLIST") { plans in
      if plans.isEmpty {
        ContentUnavailableView(
          "No Degree Plans",
          systemImage: "graduationcap",
          description: Text("No degree plans are listed on INFO.")
        )
        .listRowBackground(Color.clear)
      } else {
        Section {
          ForEach(plans) { plan in
            NavigationLink(value: Route.plan(plan)) {
              VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                  Text(planTitle(plan))
                    .font(.headline)
                  Spacer()
                  if !plan.type.isEmpty {
                    Text(plan.type)
                      .font(.caption.weight(.medium))
                      .padding(.horizontal, 8)
                      .padding(.vertical, 2)
                      .background(Color(.tertiarySystemFill), in: Capsule())
                      .foregroundStyle(.secondary)
                  }
                }

                if !plan.degree.isEmpty && !plan.major.isEmpty {
                  Text(plan.degree)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }

                let details = [
                  plan.catalogYear.isEmpty ? nil : "Catalog \(plan.catalogYear)",
                  plan.plannedGraduation.isEmpty ? nil : "Grad \(plan.plannedGraduation)"
                ].compactMap { $0 }.joined(separator: " · ")

                if !details.isEmpty {
                  Text(details)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
              }
              .padding(.vertical, 2)
            }
          }
        }
      }
    }
    .navigationTitle("Degree plan")
    .navigationBarTitleDisplayMode(.inline)
  }

  private func planTitle(_ plan: DegreePlanSummary) -> String {
    if !plan.major.isEmpty { return plan.major }
    if !plan.degree.isEmpty { return plan.degree }
    return "Degree Plan"
  }
}
