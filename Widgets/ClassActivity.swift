import ActivityKit
import SwiftUI
import WidgetKit

struct ClassActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: ClassAttributes.self) { context in
      LockScreenClass(item: context.attributes, isOn: isOn(context)).widgetURL(Destination.schedule.url)
    } dynamicIsland: { context in
      let item = context.attributes, isOn = isOn(context)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          VStack(alignment: .leading, spacing: 0) {
            Text(isOn ? "Ends in" : "Starts in").font(.subheadline).foregroundStyle(.secondary)
            Text(item.room).font(.title3.bold()).lineLimit(1)
          }
        }
        DynamicIslandExpandedRegion(.trailing) {
          Countdown(item: item, isOn: isOn).font(.title.bold()).multilineTextAlignment(.trailing).frame(maxWidth: 110, alignment: .trailing)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 6) {
            Text(item.title).font(.headline).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Progress(item: item, isOn: isOn)
          }
        }
      } compactLeading: {
        Text(item.room).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: 58)
      } compactTrailing: {
        Countdown(item: item, isOn: isOn).font(.caption.weight(.semibold)).multilineTextAlignment(.trailing)
          .foregroundStyle(isOn ? .now : .primary).frame(maxWidth: 52)
      } minimal: {
        Countdown(item: item, isOn: isOn).font(.caption2.weight(.semibold)).minimumScaleFactor(0.6)
      }
      .widgetURL(Destination.schedule.url)
    }
  }

  private func isOn(_ context: ActivityViewContext<ClassAttributes>) -> Bool { context.isStale || context.attributes.start <= .now }
}

private struct Countdown: View {
  let item: ClassAttributes
  let isOn: Bool
  var body: some View {
    // Starts well before it's shown, so the range is always valid.
    Text(timerInterval: isOn ? item.start...item.end : item.opens.addingTimeInterval(-3600)...item.start, countsDown: true).monospacedDigit()
  }
}

private struct Progress: View {
  let item: ClassAttributes
  let isOn: Bool
  var body: some View {
    ProgressView(timerInterval: isOn ? item.start...item.end : item.opens...item.start, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
      .tint(isOn ? .now : .brand)
  }
}

private struct LockScreenClass: View {
  let item: ClassAttributes
  let isOn: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          Text(item.title).font(.headline).lineLimit(2)
          Text(item.room).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.7)
        }
        Spacer(minLength: 0)
        VStack(alignment: .trailing, spacing: 2) {
          HStack(spacing: 5) {
            if isOn { Circle().fill(Color.now).frame(width: 8, height: 8) }
            Text(isOn ? "Ends in" : "Starts in").font(.subheadline)
          }
          Countdown(item: item, isOn: isOn).font(.title.bold()).multilineTextAlignment(.trailing).frame(maxWidth: 130, alignment: .trailing)
        }
      }
      Progress(item: item, isOn: isOn)
      HStack { Text(item.start, format: Campus.time); Spacer(); Text(item.end, format: Campus.time) }.font(.caption).foregroundStyle(.secondary)
    }
    .padding()
  }
}
