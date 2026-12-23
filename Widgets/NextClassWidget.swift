import InfoKit
import SwiftUI
import WidgetKit

struct ClassEntry: TimelineEntry {
  var date: Date
  /// The class going on or coming up, then what follows it that day.
  var slots: [ClassSlot] = []
  var day: CalendarDay?
  var hasSchedule = false

  var isNow: Bool { slots.first.map { day == Campus.day(date) && $0.start <= Campus.minute(date) } ?? false }
  /// "Now", "Today", "Tomorrow", "Mon, Jan 12"
  var dayText: String {
    guard let day else { return "" }
    if isNow { return "Now" }
    switch Campus.days(from: Campus.day(date), to: day) {
    case ...0: return "Next"
    case 1: return "Tomorrow"
    default: return Campus.shortestDayText(day)
    }
  }
}

struct ClassProvider: TimelineProvider {
  func placeholder(in _: Context) -> ClassEntry { .init(date: .now, slots: [Self.sample], day: Campus.day(.now), hasSchedule: true) }
  func getSnapshot(in context: Context, completion: @escaping (ClassEntry) -> Void) {
    let entry = Self.entry(at: Campus.clock(), schedules: SharedStore.load(.snapshot, as: Snapshot.self)?.schedules ?? [])
    completion(context.isPreview && entry.slots.isEmpty ? placeholder(in: context) : entry)
  }

  /// Changes when a class starts or ends, and at midnight. Covers two days, then asks again.
  func getTimeline(in _: Context, completion: @escaping (Timeline<ClassEntry>) -> Void) {
    DaysOff.shared.reload()
    let schedules = SharedStore.load(.snapshot, as: Snapshot.self)?.schedules ?? []
    let now = Campus.clock(), today = Campus.day(now)
    var times = [now]
    for offset in 0..<2 {
      let day = Campus.adding(offset, to: today), midnight = day.date(calendar: Campus.calendar)
      let minutes = [0] + ClassSlot.on(day, in: schedules).flatMap { [$0.start, $0.end] }
      times += minutes.compactMap { Campus.calendar.date(bySettingHour: $0 / 60, minute: $0 % 60, second: 0, of: midnight) }.filter { $0 > now }
    }
    let shift = now.timeIntervalSince(.now)  // debug clock
    let entries = Set(times).sorted().map { time in
      var entry = Self.entry(at: time, schedules: schedules)
      entry.date = time.addingTimeInterval(-shift)
      return entry
    }
    completion(Timeline(entries: entries, policy: .after((entries.last?.date ?? .now).addingTimeInterval(3600))))
  }

  static func entry(at time: Date, schedules: [SemesterSchedule]) -> ClassEntry {
    let today = Campus.day(time), minute = Campus.minute(time)
    guard let next = ClassSlot.nextDay(from: today, in: schedules, where: { _ in true }) else { return .init(date: time, hasSchedule: !schedules.isEmpty) }
    let left = next.day == today ? next.slots.filter { minute < $0.end } : next.slots
    if !left.isEmpty { return .init(date: time, slots: left, day: next.day, hasSchedule: true) }
    guard let later = ClassSlot.nextDay(from: Campus.adding(1, to: today), in: schedules) else { return .init(date: time, hasSchedule: true) }
    return .init(date: time, slots: later.slots, day: later.day, hasSchedule: true)
  }

  private static let sample = ClassSlot(course: ScheduledCourse(seq: "", dept: "CSCI", number: "3103", title: "Algorithms", timeSlot: "", room: "TH 210", instructor: "",
    meeting: Meeting(daysText: "", timeText: "", days: [], startMinute: 600, endMinute: 650), credits: 3), semester: "", start: 600, end: 650)
}

struct NextClassWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "class", provider: ClassProvider()) { NextClassView(entry: $0).widgetURL(Destination.schedule.url).containerBackground(.background, for: .widget) }
      .configurationDisplayName("Next Class")
      .description("Your next class and its room.")
      .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline, .accessoryCircular])
  }
}

private struct NextClassView: View {
  let entry: ClassEntry
  @Environment(\.widgetFamily) private var family

  var body: some View {
    if let slot = entry.slots.first {
      switch family {
      case .accessoryInline: Text("\(slot.course.roomText), \(entry.isNow ? "now" : ScheduleLogic.timeText(slot.start))")
      case .accessoryCircular:
        VStack(spacing: 0) {
          Text(slot.course.roomText).font(.headline).minimumScaleFactor(0.5).lineLimit(2).multilineTextAlignment(.center)
          Text(ScheduleLogic.timeText(slot.start)).font(.caption2).minimumScaleFactor(0.6).lineLimit(1)
        }
      case .accessoryRectangular:
        VStack(alignment: .leading, spacing: 0) {
          Text(slot.course.roomText).font(.headline).widgetAccentable()
          Text(slot.title)
          Text(when(slot)).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
      case .systemMedium:
        HStack(alignment: .top, spacing: 16) {
          main(slot).frame(maxWidth: .infinity, alignment: .leading)
          VStack(alignment: .leading, spacing: 8) {
            Text("After that").font(.caption).foregroundStyle(.secondary)
            if entry.slots.count == 1 { Text("Nothing else").font(.subheadline) }
            ForEach(entry.slots.dropFirst().prefix(3)) { next in
              VStack(alignment: .leading, spacing: 0) {
                Text(next.course.roomText).font(.subheadline.weight(.semibold))
                Text("\(ScheduleLogic.timeText(next.start)) \(next.title)").font(.caption).foregroundStyle(.secondary)
              }
              .lineLimit(1)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity, alignment: .top)
      default: main(slot).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }
    } else {
      Text(entry.hasSchedule ? "No upcoming classes" : "Open Better INFO to load your schedule")
        .font(family == .systemSmall || family == .systemMedium ? .subheadline : .caption).foregroundStyle(.secondary)
    }
  }

  private func when(_ slot: ClassSlot) -> String {
    entry.isNow ? "Until \(ScheduleLogic.timeText(slot.end))" : entry.dayText == "Next" ? ScheduleLogic.timeText(slot.start) : "\(entry.dayText), \(ScheduleLogic.timeText(slot.start))"
  }

  private func main(_ slot: ClassSlot) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 5) {
        if entry.isNow { Circle().fill(Color.now).frame(width: 8, height: 8) }
        Text(entry.dayText).font(.caption.weight(.semibold)).foregroundStyle(entry.isNow ? .primary : .secondary)
      }
      Text(slot.course.roomText).font(.title2.bold()).minimumScaleFactor(0.6).lineLimit(2)
      Spacer(minLength: 0)
      Text(slot.title).font(.subheadline.weight(.semibold)).foregroundStyle(.brand).lineLimit(2).minimumScaleFactor(0.85)
      Text(entry.isNow ? "Until \(ScheduleLogic.timeText(slot.end))" : ScheduleLogic.timeText(slot.start)).font(.subheadline)
    }
    .lineLimit(1)
  }
}
