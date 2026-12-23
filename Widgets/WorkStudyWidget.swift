import ActivityKit
import AppIntents
import InfoKit
import SwiftUI
import WidgetKit

struct ShiftEntry: TimelineEntry {
  var date: Date
  var shift: Shift?
  var unpaid: Double?
  var left: Double?
}

struct ShiftProvider: TimelineProvider {
  func placeholder(in _: Context) -> ShiftEntry { .init(date: .now, unpaid: 12.5, left: 87.5) }
  func getSnapshot(in _: Context, completion: @escaping (ShiftEntry) -> Void) { completion(Self.now()) }
  func getTimeline(in _: Context, completion: @escaping (Timeline<ShiftEntry>) -> Void) { completion(Timeline(entries: [Self.now()], policy: .never)) }
  private static func now() -> ShiftEntry {
    let snapshot = SharedStore.load(.snapshot, as: Snapshot.self)
    return .init(date: .now, shift: SharedStore.load(.shift, as: Shift.self), unpaid: snapshot?.unpaidHours, left: snapshot?.hoursLeft)
  }
}

struct WorkStudyWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "workstudy", provider: ShiftProvider()) { entry in
      WorkStudyWidgetView(entry: entry)
        .widgetURL((entry.shift == nil ? Destination.hours : .shift).url)
        .containerBackground(.background, for: .widget)
    }
    .configurationDisplayName("Work Study")
    .description("Your unpaid hours, and a button to start or end a shift.")
    .supportedFamilies([.systemSmall])
  }
}

private struct WorkStudyWidgetView: View {
  let entry: ShiftEntry

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      if let shift = entry.shift {
        if let end = shift.end {
          Text("Not added yet").font(.caption.weight(.semibold))
          Text(Shift.rounded(end.timeIntervalSince(shift.start)).hoursPhrase).font(.title2.bold())
          Spacer(minLength: 0)
          Text("Tap to add these hours to INFO.").font(.caption).foregroundStyle(.secondary)
        } else {
          HStack(spacing: 5) { Circle().fill(Color.now).frame(width: 8, height: 8); Text("On shift").font(.caption.weight(.semibold)) }
          Text(shift.start, style: .timer).font(.title2.bold().monospacedDigit())
          Text("Since \(shift.start.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(.secondary)
          Spacer(minLength: 0)
          button("End Shift", EndShiftIntent())
        }
      } else {
        Text("Unpaid hours").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        Text(entry.unpaid?.hoursText ?? "–").font(.title.bold())
        if let left = entry.left { Text("\(left.hoursText) left").font(.caption).foregroundStyle(.secondary) }
        Spacer(minLength: 0)
        button("Start Shift", StartShiftIntent())
      }
    }
    .monospacedDigit()
    .lineLimit(2)
    .minimumScaleFactor(0.8)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private func button(_ title: String, _ intent: some AppIntent) -> some View {
    Button(intent: intent) { Text(title).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity) }.tint(.brand)
  }
}

struct ShiftActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: ShiftAttributes.self) { context in
      LockScreenShift(shift: context.state).widgetURL(Destination.shift.url)
    } dynamicIsland: { context in
      let shift = context.state
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) { Text(shift.end == nil ? "On shift" : "Shift ended").font(.headline) }
        DynamicIslandExpandedRegion(.trailing) { length(shift).font(.headline.monospacedDigit()).multilineTextAlignment(.trailing) }
        DynamicIslandExpandedRegion(.bottom) {
          if shift.end == nil { Button(intent: EndShiftIntent()) { Text("End Shift").frame(maxWidth: .infinity) }.tint(.now) } else {
            Text("Tap to add these hours to INFO.").font(.subheadline).foregroundStyle(.secondary)
          }
        }
      } compactLeading: {
        Image(systemName: shift.end == nil ? "stopwatch.fill" : "checkmark").foregroundStyle(.now)
      } compactTrailing: { length(shift).monospacedDigit().frame(maxWidth: 56) } minimal: {
        Image(systemName: "stopwatch.fill").foregroundStyle(.now)
      }
      .widgetURL(Destination.shift.url)
    }
  }
}

@ViewBuilder private func length(_ shift: Shift) -> some View {
  if let end = shift.end { Text("\(Shift.rounded(end.timeIntervalSince(shift.start)).hoursText) h") } else { Text(shift.start, style: .timer) }
}

private struct LockScreenShift: View {
  let shift: Shift
  var body: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        if let end = shift.end {
          Text("Shift ended").font(.subheadline.weight(.semibold))
          Text(Shift.rounded(end.timeIntervalSince(shift.start)).hoursPhrase).font(.title2.bold())
          Text("Tap to add these hours to INFO.").font(.subheadline).foregroundStyle(.secondary)
        } else {
          HStack(spacing: 6) {
            Circle().fill(Color.now).frame(width: 9, height: 9)
            Text("On shift since \(shift.start.formatted(date: .omitted, time: .shortened))").font(.subheadline.weight(.semibold))
          }
          Text(shift.start, style: .timer).font(.title.bold().monospacedDigit())
        }
      }
      Spacer(minLength: 0)
      if shift.end == nil { Button("End Shift", intent: EndShiftIntent()).font(.headline).tint(.brand).buttonStyle(.bordered).controlSize(.large) }
    }
    .padding()
  }
}
