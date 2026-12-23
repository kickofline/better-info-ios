import InfoKit
import SwiftUI

extension Calendar {
  /// INFO dates are Gregorian even when the phone uses another calendar.
  static var info: Calendar { Calendar(identifier: .gregorian) }
}

extension CalendarDay {
  static var today: CalendarDay { CalendarDay(.now, calendar: .info) }

  /// "Mon, Dec 21", with the year when it isn't this year.
  var shortText: String {
    let style = Date.FormatStyle(calendar: .info).weekday(.abbreviated).month(.abbreviated).day()
    return date(calendar: .info).formatted(year == CalendarDay.today.year ? style : style.year())
  }

  /// "Dec 21"
  var monthDayText: String { date(calendar: .info).formatted(Date.FormatStyle(calendar: .info).month(.abbreviated).day()) }

  /// "Dec 21, 2026"
  var mediumText: String { date(calendar: .info).formatted(Date.FormatStyle(calendar: .info).month(.abbreviated).day().year()) }
}

extension Double {
  func payText(rate: Double) -> String { Decimal((self * rate * 100).rounded() / 100).moneyText }
}

/// INFO prints dates as 12/04/2026. Anything else is shown as it came.
func readableDate(_ text: String) -> String { CalendarDay(obu: text)?.mediumText ?? text }

extension WorkStudyEntry {
  var dayText: String { date?.shortText ?? dateText }
  var canChange: Bool { editHref != nil || deleteHref != nil }

  var lockedReason: String {
    switch status {
    case .paid: "Payroll processed it on \(readableDate(dateProcessed)). If it's wrong, talk to your supervisor."
    case .awaitingPayroll: "Your supervisor signed off on it on \(readableDate(supervisorSignoff)), and it's waiting for payroll. If it's wrong, talk to your supervisor."
    case .awaitingSupervisor: "It was signed off on \(readableDate(studentSignoff)) and is waiting for your supervisor. If it's wrong, talk to your supervisor."
    case .needsSignoff: "INFO doesn't allow changes to this entry."
    }
  }
}

extension WorkStudyEntry.Status {
  var text: String {
    switch self {
    case .needsSignoff: "Needs sign-off"
    case .awaitingSupervisor: "Waiting for supervisor"
    case .awaitingPayroll: "Waiting for payroll"
    case .paid: "Paid"
    }
  }
}

extension WorkStudyEntry.Status {
  var color: Color {
    switch self {
    case .needsSignoff: .orange
    case .awaitingSupervisor: .brand.opacity(0.4)
    case .awaitingPayroll, .paid: .brand
    }
  }
}

/// What to tell the student when a change failed before or after it was sent.
func changeErrorText(_ error: Error) -> String {
  (error as? PortalError)?.localizedDescription ?? (error as? WorkStudyError)?.localizedDescription ?? PortalError.unreadable.localizedDescription
}
