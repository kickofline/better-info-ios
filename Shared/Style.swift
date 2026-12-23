import SwiftUI

extension Color {
  /// OBU purple, lighter in dark mode. Same values as the AccentColor asset, which widgets can't reach.
  static let brand = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
    ? UIColor(red: 0.725, green: 0.604, blue: 0.910, alpha: 1) : UIColor(red: 0.325, green: 0.161, blue: 0.529, alpha: 1) })
  /// OBU gold. Marks what is happening right now, nothing else.
  static let now = Color(red: 1, green: 0.773, blue: 0.153)
}

extension ShapeStyle where Self == Color {
  static var brand: Color { Color.brand }
  static var now: Color { Color.now }
}

extension Double {
  /// "2.5", "0.68", "12"
  var hoursText: String { formatted(.number.precision(.fractionLength(0...2))) }
  /// "2.75 hours", "1 hour"
  var hoursPhrase: String { "\(hoursText) \(abs(self - 1) < 0.005 ? "hour" : "hours")" }
}
extension Decimal { var moneyText: String { formatted(.currency(code: "USD")) } }
