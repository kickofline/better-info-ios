import InfoKit
import SwiftUI

struct PreBillView: View {
  @Environment(AppModel.self) private var model
  private let path = "REGBILL.php?type=REGBILL&P3PROG=STU_PREBILL"

  var body: some View {
    LoadableList(source: model.preBill, fallbackPath: path) { bill in
      Section {
        AmountHeader(title: bill.balanceDue < 0 ? "Credit" : "Amount due", amount: abs(bill.balanceDue), note: bill.dueLabel)
      } header: { if !bill.title.isEmpty { Text(bill.title) } }
      lines(bill.lines.filter { !$0.isAid }, title: "Charges", total: bill.totalCharges, totalLabel: "Total charges")
      lines(bill.lines.filter(\.isAid), title: "Aid", total: bill.totalAid, totalLabel: "Total aid")
      Section {
        NavigationLink("Open pre-bill on INFO", value: Route.web(title: "Pre-bill", path: path))
      } footer: { Text("These are the amounts OBU expects. Your account balance shows what has been charged so far.") }
    }
    .navigationTitle("Pre-bill")
    .navigationBarTitleDisplayMode(.inline)
  }

  private func lines(_ lines: [PreBill.Line], title: String, total: Decimal, totalLabel: String) -> some View {
    Section(title) {
      if lines.isEmpty { Text("None listed").foregroundStyle(.secondary) }
      ForEach(Array(lines.enumerated()), id: \.offset) { _, line in LabeledContent(line.description) { MoneyText(line.amount) } }
      LabeledContent(totalLabel) { MoneyText(total) }.fontWeight(.semibold)
    }
  }
}
