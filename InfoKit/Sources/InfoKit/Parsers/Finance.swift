import Foundation
import SwiftSoup

extension InfoParser {
  public static func account(_ html: String) throws -> AccountSummary {
    let doc = try page(html, "Account") { $0.content.firstMatch(of: /(?i)Current Account Balance|Statement History|Student Financial Information/) != nil }
    var result = AccountSummary(currentBalance: 0, housingDeposit: 0, statements: [])
    var foundBalance = false
    for row in doc.all("tr") where row.one("table") == nil {
      let c = row.values
      guard c.count >= 2 else { continue }
      if c[0].localizedCaseInsensitiveContains("Current Account Balance") {
        // The statements on this page mark money owed to the student with the word "Credit".
        foundBalance = c.dropFirst().contains { $0.firstMatch(of: /\d/) != nil }
        let amount = c[1].money, isCredit = c.dropFirst().contains { $0.localizedCaseInsensitiveContains("credit") }
        result.currentBalance = isCredit && amount > 0 ? -amount : amount
      }
      if c[0].localizedCaseInsensitiveContains("Housing Deposit Paid") { result.housingDeposit = c[1].money }
    }
    try require(foundBalance, "Account balance")
    let history = doc.all("table").last { $0.content.contains("Statement History") }
    for row in history?.rows ?? [] {
      let c = row.values
      guard let i = c.firstIndex(where: { CalendarDay(obu: $0) != nil }) else { continue }
      var amounts = [Decimal]()
      for value in c.dropFirst(i+1) {
        if value.lowercased() == "credit", let last = amounts.indices.last, amounts[last] > 0 {
          amounts[last] = -amounts[last]
        } else if value.firstMatch(of: /\d/) != nil { amounts.append(value.money) }
      }
      guard amounts.count >= 4 else { continue }
      result.statements.append(.init(dateText: c[i], previousBalance: amounts[0], charges: amounts[1],
        credits: amounts[2], newBalance: amounts[3], paymentDue: amounts.count >= 5 ? amounts[4] : amounts[3]))
    }
    return result
  }

  public static func preBill(_ html: String) throws -> PreBill {
    let doc = try page(html, "Pre-bill") { $0.content.firstMatch(of: /(?i)Total anticipated charges|Pre-Bill Display/) != nil }
    let title = doc.content.firstMatch(of: /(?i)Statement for .+?Registration/).map { String($0.0) } ?? ""
    var bill = PreBill(title: title, dueLabel: "Balance Due", balanceDue: 0, totalCharges: 0, totalAid: 0, lines: [])
    var aid = false
    let table = doc.all("table").last { $0.content.localizedCaseInsensitiveContains("Total anticipated charges") }
    for row in table?.rows ?? [] {
      let c = row.values, text = row.content.lowercased()
      let amount = c.last { $0.firstMatch(of: /\d*\.\d{2}/) != nil }?.money ?? 0
      if text.contains("total anticipated charges") { bill.totalCharges = amount; aid = true }
      else if text.contains("total anticipated financial aid") { bill.totalAid = amount }
      else if text.contains("balance due") {
        bill.dueLabel = c.first?.nonempty ?? "Balance Due"
        bill.balanceDue = amount
      } else if c.count >= 3, c[0].wholeMatch(of: /\d{3}-\d{4}/) != nil {
        bill.lines.append(.init(code: c[0], description: c[1], amount: amount, isAid: aid))
      }
    }
    return bill
  }
}
