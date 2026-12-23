import InfoKit
import SwiftUI

struct WorkStudySummaryView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    let store = model.workStudy
    LoadableList(source: store.summary, fallbackPath: "ws_stuhrssummary.php") { summary in
      let totals = summary.totals
      Section("Paid") {
        LabeledContent("Hours", value: totals.hoursPaid.hoursText)
        LabeledContent("Amount") { Text(Decimal(totals.amountPaid).moneyText).privacySensitive() }
      }
      Section("Not paid yet") {
        LabeledContent("Hours", value: totals.unpaidHours.hoursText)
        if let rate = totals.hourlyRate {
          LabeledContent("Estimated pay") { Text(totals.unpaidHours.payText(rate: rate)).privacySensitive() }
        }
      }
      Section {
        LabeledContent("Unpaid portion", value: totals.availableHours.hoursPhrase)
        LabeledContent("Amount") { Text(Decimal(totals.availableAmount).moneyText).privacySensitive() }
        LabeledContent("Hours left to work", value: totals.hoursLeft.hoursText)
      } header: { Text("Award") } footer: { Text("The unpaid portion includes hours you've logged that haven't been paid yet.") }
      Section("Hours by pay date") {
        if summary.rows.isEmpty { Text("Nothing here yet.").foregroundStyle(.secondary) }
        ForEach(Array(summary.rows.enumerated()), id: \.offset) { _, row in
          LabeledContent(readableDate(row.label), value: row.hours.hoursText)
        }
      }
    }
    .monospacedDigit()
    .navigationTitle("Hours Summary")
    .navigationBarTitleDisplayMode(.inline)
    .task {
      // Hours logged since this page was read would be missing from it.
      if let read = store.summary.updatedAt, let changed = store.page.updatedAt, read < changed { await store.summary.refresh() }
    }
  }
}
