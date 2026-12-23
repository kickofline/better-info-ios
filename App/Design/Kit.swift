import InfoKit
import SwiftUI

// Shared look: system type and grouped lists, one purple accent, gold only for "now".

extension Color {
  static let brand = Color("AccentColor")
  /// OBU gold. Marks what is happening right now, nothing else.
  static let now = Color(red: 1, green: 0.773, blue: 0.153)
  /// Stable, readable colors for telling courses apart. Same course code, same color everywhere.
  static func course(_ code: String) -> Color { coursePalette[courseIndex(code)] }

  /// The same colors, moved where two courses in one schedule would share one.
  static func courses(_ codes: [String]) -> [String: Color] {
    var used = Set<Int>(), colors: [String: Color] = [:]
    for code in Set(codes).sorted() {
      let first = courseIndex(code)
      let index = (0..<coursePalette.count).map { (first + $0) % coursePalette.count }.first { !used.contains($0) } ?? first
      used.insert(index)
      colors[code] = coursePalette[index]
    }
    return colors
  }

  private static let coursePalette: [Color] = [.indigo, .teal, .orange, .pink, .blue, .green, .brown, .red]
  private static func courseIndex(_ code: String) -> Int {
    Int(code.unicodeScalars.reduce(UInt32(5381)) { ($0 &* 33) &+ $1.value } % UInt32(coursePalette.count))
  }
}

extension ShapeStyle where Self == Color {
  static var brand: Color { Color.brand }
  static var now: Color { Color.now }
}

/// Standard screen for one page of INFO data: loads on appear, pulls to refresh, keeps showing the saved copy when offline.
/// `content` supplies List sections.
struct LoadableList<Value: Codable, Content: View>: View {
  let source: Loadable<Value>
  /// INFO path offered as "Open on INFO" when the page can't be read.
  var fallbackPath: String?
  @ViewBuilder let content: (Value) -> Content

  var body: some View {
    List {
      if let value = source.value {
        if source.error != nil { StaleNotice(updatedAt: source.updatedAt, error: source.error) }
        content(value)
      }
    }
    .overlay { if source.value == nil { LoadingOrError(isLoading: source.isLoading, error: source.error, fallbackPath: fallbackPath) { await source.refresh() } } }
    .refreshable { await source.refresh() }
    .task { await source.load() }
  }
}

/// Fills an empty screen: a spinner, or what went wrong and how to retry.
struct LoadingOrError: View {
  let isLoading: Bool
  let error: PortalError?
  var fallbackPath: String?
  let retry: () async -> Void
  var body: some View {
    if let error, !isLoading {
      ContentUnavailableView {
        Label(error == .offline ? "No connection" : "Couldn't load this page", systemImage: error == .offline ? "wifi.slash" : "exclamationmark.triangle")
      } description: { Text(error.localizedDescription) } actions: {
        Button("Try Again") { Task { await retry() } }.buttonStyle(.brandProminent)
        if let fallbackPath, error == .unreadable { NavigationLink("Open on INFO", value: Route.web(title: "INFO", path: fallbackPath)) }
      }
    } else { ProgressView() }
  }
}

/// One row saying the screen shows a saved copy, and why.
struct StaleNotice: View {
  let updatedAt: Date?
  let error: PortalError?
  var body: some View {
    Label {
      VStack(alignment: .leading, spacing: 2) {
        if let updatedAt { Text("Saved copy from \(updatedAt, format: .relative(presentation: .named))") }
        if let error { Text(error.localizedDescription).foregroundStyle(.secondary) }
      }.font(.footnote)
    } icon: { Image(systemName: error == .offline ? "wifi.slash" : "exclamationmark.triangle").foregroundStyle(.secondary) }
  }
}

/// A private value (box combination, Wi-Fi password): hidden until tapped, hidden again when the app leaves the screen.
struct SecretText: View {
  let value: String
  var font: Font = .body.monospaced()
  @Binding var isRevealed: Bool
  @Environment(\.scenePhase) private var scenePhase
  var body: some View {
    Text(isRevealed ? value : String(repeating: "•", count: min(max(value.count, 6), 12)))
      .font(font)
      .contentTransition(.numericText())
      .privacySensitive()
      .accessibilityLabel(isRevealed ? value : "Hidden")
      .onChange(of: scenePhase) { if scenePhase != .active { isRevealed = false } }
      .onDisappear { isRevealed = false }
  }
}

/// The system's prominent button. The accent is light in dark mode, where the usual white text is hard to read.
struct BrandProminentButtonStyle: PrimitiveButtonStyle {
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.isEnabled) private var isEnabled
  func makeBody(configuration: Configuration) -> some View {
    Button(role: configuration.role, action: configuration.trigger) {
      configuration.label.foregroundStyle(!isEnabled ? AnyShapeStyle(.secondary) : AnyShapeStyle(colorScheme == .dark ? Color.black : .white))
    }
    .buttonStyle(.borderedProminent)
  }
}
extension PrimitiveButtonStyle where Self == BrandProminentButtonStyle { static var brandProminent: BrandProminentButtonStyle { .init() } }

struct CopyButton: View {
  let value: String
  var label = "Copy"
  @State private var copied = false
  var body: some View {
    Button(copied ? "Copied" : label, systemImage: copied ? "checkmark" : "doc.on.doc") {
      // Private values leave the clipboard after two minutes and stay on this device.
      UIPasteboard.general.setItems([["public.utf8-plain-text": value]], options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(120)])
      copied = true
      Task { try? await Task.sleep(for: .seconds(2)); copied = false }
    }
    .sensoryFeedback(.success, trigger: copied) { _, new in new }
  }
}

extension Double {
  /// "2.5", "0.68", "12"
  var hoursText: String { formatted(.number.precision(.fractionLength(0...2))) }
}
extension Decimal { var moneyText: String { formatted(.currency(code: "USD")) } }

extension Meeting {
  /// "10:00 AM to 10:50 AM", or nil when TBA.
  var timeRangeText: String? {
    guard let startMinute, let endMinute else { return nil }
    return "\(ScheduleLogic.timeText(startMinute)) to \(ScheduleLogic.timeText(endMinute))"
  }
  /// "Mon, Wed, Fri", or nil when TBA.
  var dayNamesText: String? { days.isEmpty ? nil : days.map(\.shortName).joined(separator: ", ") }
}
