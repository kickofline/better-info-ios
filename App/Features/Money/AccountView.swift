import InfoKit
import SwiftUI

struct AccountView: View {
  @Environment(AppModel.self) private var model
  private let path = "FININFO.php?View=Student&P3PROG=STU_FININFO"

  var body: some View {
    LoadableList(source: model.account, fallbackPath: path) { account in
      Section {
        AmountHeader(title: account.currentBalance.balanceTitle, amount: abs(account.currentBalance), note: account.currentBalance.balanceNote)
        LabeledContent("Housing deposit paid") { MoneyText(account.housingDeposit) }
      }
      Section {
        NavigationLink("Pay or see recent transactions on INFO", value: Route.web(title: "Account balance", path: path))
      }
      Section("Statements") {
        if account.statements.isEmpty { Text("No statements yet").foregroundStyle(.secondary) }
        ForEach(Array(account.statements.enumerated()), id: \.offset) { _, statement in
          NavigationLink { StatementView(statement: statement) } label: {
            LabeledContent(statement.dateText.infoDateText) { MoneyText(balance: statement.newBalance) }
          }
        }
      }
    }
    .navigationTitle("Account balance")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct StatementView: View {
  let statement: AccountStatement
  var body: some View {
    List {
      Section {
        LabeledContent("Previous balance") { MoneyText(balance: statement.previousBalance) }
        LabeledContent("Charges") { MoneyText(statement.charges) }
        LabeledContent("Payments and credits") { MoneyText(statement.credits) }
        LabeledContent("New balance") { MoneyText(balance: statement.newBalance) }.fontWeight(.semibold)
        LabeledContent("Payment due") { MoneyText(balance: statement.paymentDue) }
      }
      Section {
        NavigationLink("View full statement") { PortalWebView(title: "Statement", path: "FININFO.php?task=ViewStatement&sdat=\(statement.dateText)") }
      }
    }
    .navigationTitle(statement.dateText.infoDateText)
    .navigationBarTitleDisplayMode(.inline)
  }
}

/// The one number a money screen is about, with what it means above it.
struct AmountHeader: View {
  let title: String
  let amount: Decimal
  let note: String
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.headline)
      Text(amount.moneyText).font(.largeTitle.bold().monospacedDigit()).minimumScaleFactor(0.6).lineLimit(1).privacySensitive()
      if !note.isEmpty { Text(note).font(.subheadline).foregroundStyle(.secondary) }
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
  }
}

struct MoneyText: View {
  private let text: String
  init(_ amount: Decimal) { text = amount.moneyText }
  /// A running balance: below zero means OBU owes the student.
  init(balance: Decimal) { text = balance < 0 ? "\(abs(balance).moneyText) credit" : balance.moneyText }
  var body: some View { Text(text).monospacedDigit().privacySensitive() }
}

private extension Decimal {
  var balanceTitle: String { self > 0 ? "You owe" : self < 0 ? "You have a credit" : "Nothing due" }
  var balanceNote: String { self < 0 ? "OBU owes you this amount." : "" }
}
