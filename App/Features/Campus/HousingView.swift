import InfoKit
import SwiftUI

struct HousingView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    LoadableList(source: model.housing, fallbackPath: "STUSERVINFO.php?P3PROG=STUSERVINFO") { housing in
      let hasResidence = !housing.residenceHall.isEmpty || !housing.room.isEmpty || !housing.roommate.isEmpty
      let hasChapel = !housing.chapelSeat.isEmpty || !housing.chapelAsOf.isEmpty || housing.chapelAbsences > 0 || housing.chapelCredits > 0

      if !hasResidence && !hasChapel {
        ContentUnavailableView(
          "No Housing Information",
          systemImage: "building.2",
          description: Text("No residence hall or chapel details are listed on INFO.")
        )
        .listRowBackground(Color.clear)
      } else {
        if hasResidence {
          Section("Residence") {
            if !housing.residenceHall.isEmpty {
              LabeledContent("Residence Hall", value: housing.residenceHall)
            }
            if !housing.room.isEmpty {
              LabeledContent("Room", value: housing.room)
            }
            if !housing.roommate.isEmpty {
              LabeledContent("Roommate", value: housing.roommate)
            }
          }
        }

        if hasChapel {
          Section("Chapel") {
            if !housing.chapelSeat.isEmpty {
              LabeledContent("Seat", value: housing.chapelSeatText)
            }
            LabeledContent {
              Text("\(housing.chapelAbsences)")
                .monospacedDigit()
            } label: {
              VStack(alignment: .leading, spacing: 2) {
                Text("Absences")
                if !housing.chapelAsOf.isEmpty {
                  Text("As of \(housing.chapelAsOf)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
              }
            }
            LabeledContent("Cumulative Credits") {
              Text("\(housing.chapelCredits)")
                .monospacedDigit()
            }
          }
        }
      }
    }
    .navigationTitle("Housing and chapel")
    .navigationBarTitleDisplayMode(.inline)
  }
}

extension Housing {
  /// "Row M, Seat 142" from INFO's "Row: M Seat: 142".
  var chapelSeatText: String {
    guard let m = chapelSeat.wholeMatch(of: /(?i)\s*row:?\s*(\S+?),?\s+seat:?\s*(\S+)\s*/) else { return chapelSeat }
    return "Row \(m.1), Seat \(m.2)"
  }
}
