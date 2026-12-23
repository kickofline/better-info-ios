import SwiftUI
import WidgetKit

struct FlexEntry: TimelineEntry {
  var date: Date
  var flex: DiningReport.Flex?
  var isConnected = false
  /// Read fine, but there's no plan: the time between semesters.
  var isOff = false
  /// The semester and day the numbers are from, once it's over.
  var over: String?
  var updated: Date?
}

struct FlexProvider: TimelineProvider {
  func placeholder(in _: Context) -> FlexEntry {
    .init(date: .now, flex: .init(balance: 212.4, started_with: 400, spent: 187.6, week_budget: 18, week_spent: 6.45), isConnected: true, updated: .now)
  }
  func getSnapshot(in context: Context, completion: @escaping (FlexEntry) -> Void) {
    let entry = Self.entry(SharedStore.load(.dining, as: DiningLink.self))
    completion(context.isPreview && entry.flex == nil ? placeholder(in: context) : entry)
  }

  /// Reads new numbers every three hours. The app reloads this whenever it has newer ones.
  func getTimeline(in _: Context, completion: @escaping (Timeline<FlexEntry>) -> Void) {
    nonisolated(unsafe) let completion = completion
    Task {
      var isReading = false
      var link = SharedStore.load(.dining, as: DiningLink.self)
      if let current = link, current.report?.updatedAt.map({ Date.now.timeIntervalSince($0) > 2 * 3600 }) ?? true,
        let fresh = try? await current.fetch(refresh: true) {
        // Not saved: the app owns the shared copy and may be changing it.
        if fresh.dining != nil { link?.report = fresh }
        isReading = fresh.status == .loading
      }
      // The student may have disconnected or signed out while this was loading.
      let now = SharedStore.load(.dining, as: DiningLink.self)
      if now?.token != link?.token { link = now }
      completion(Timeline(entries: [Self.entry(link)], policy: .after(.now.addingTimeInterval(isReading ? 120 : 3 * 3600))))
    }
  }

  private static func entry(_ link: DiningLink?) -> FlexEntry {
    let dining = link?.report?.dining, isOff = dining.map { !$0.hasPlan } ?? false
    return .init(date: .now, flex: isOff ? nil : dining?.flex, isConnected: link != nil, isOff: isOff, over: link?.report?.overText, updated: link?.report?.updatedAt)
  }
}

struct FlexWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "flex", provider: FlexProvider()) { FlexWidgetView(entry: $0).widgetURL(Destination.dining.url).containerBackground(.background, for: .widget) }
      .configurationDisplayName("Flex Bucks")
      .description("What's left of your Flex Bucks.")
      .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
  }
}

private struct FlexWidgetView: View {
  let entry: FlexEntry
  @Environment(\.widgetFamily) private var family

  private func dollars(_ value: Double) -> String { value.formatted(.currency(code: "USD").precision(.fractionLength(0))) }

  var body: some View {
    if let flex = entry.flex {
      switch family {
      case .accessoryCircular:
        Gauge(value: flex.share) { Text("Flex") } currentValueLabel: { Text(dollars(flex.balance)) }.gaugeStyle(.accessoryCircular)
      case .accessoryRectangular:
        VStack(alignment: .leading, spacing: 2) {
          Text("\(flex.balance.formatted(.currency(code: "USD"))) Flex").font(.headline)
          Gauge(value: flex.share) { EmptyView() }.gaugeStyle(.accessoryLinearCapacity)
          if let out = flex.runs_out { Text("Runs out \(out)").font(.caption).foregroundStyle(.secondary) }
        }
      default:
        VStack(alignment: .leading, spacing: 2) {
          Text("Flex Bucks").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
          Text(flex.balance, format: .currency(code: "USD")).font(.title2.bold()).minimumScaleFactor(0.7).lineLimit(1)
          Spacer(minLength: 0)
          ProgressView(value: flex.share).tint(.brand)
          Text(entry.over ?? flex.runs_out.map { "Runs out \($0)" } ?? "of \(dollars(flex.started_with))").font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }
    } else {
      Text(entry.isOff ? "No dining plan right now" : entry.isConnected ? "Open Better INFO to finish connecting dining" : "Connect Dining in Better INFO to see your Flex Bucks").font(.caption).foregroundStyle(.secondary)
    }
  }
}

/// What's left of this week's share, so the balance lasts to the end of the semester.
struct FlexWeekWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "flexweek", provider: FlexProvider()) { FlexWeekView(entry: $0).widgetURL(Destination.dining.url).containerBackground(.background, for: .widget) }
      .configurationDisplayName("Flex This Week")
      .description("What you can still spend this week and stay on track.")
      .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
  }
}

private struct FlexWeekView: View {
  let entry: FlexEntry
  @Environment(\.widgetFamily) private var family

  private func dollars(_ value: Double) -> String { value.formatted(.currency(code: "USD").precision(.fractionLength(0))) }

  var body: some View {
    if let flex = entry.flex, let left = flex.weekLeft, let budget = flex.week_budget {
      let isOver = left < 0
      switch family {
      case .accessoryCircular:
        Gauge(value: flex.weekShare) { Text("Week") } currentValueLabel: { Text(dollars(left)) }.gaugeStyle(.accessoryCircular)
      case .accessoryRectangular:
        VStack(alignment: .leading, spacing: 2) {
          Text("\(abs(left).formatted(.currency(code: "USD"))) \(isOver ? "over" : "left")").font(.headline)
          Gauge(value: flex.weekShare) { EmptyView() }.gaugeStyle(.accessoryLinearCapacity)
          Text("of \(dollars(budget)) Flex this week").font(.caption).foregroundStyle(.secondary)
        }
      default:
        VStack(alignment: .leading, spacing: 2) {
          Text("Flex this week").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
          Text(abs(left), format: .currency(code: "USD")).font(.title2.bold()).minimumScaleFactor(0.7).lineLimit(1)
          Text(isOver ? "over" : "left").font(.subheadline)
          Spacer(minLength: 0)
          ProgressView(value: flex.weekShare).tint(.brand)
          Text("of \(dollars(budget)) to stay on track").font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }
    } else {
      Text(!entry.isConnected ? "Connect Dining in Better INFO to see what you can spend this week"
        : entry.isOff ? "No dining plan right now" : entry.flex == nil ? "Open Better INFO to finish connecting dining" : "Your weekly amount shows up once the next semester starts")
        .font(.caption).foregroundStyle(.secondary)
    }
  }
}
