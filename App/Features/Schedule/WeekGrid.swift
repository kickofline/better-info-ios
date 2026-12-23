import InfoKit
import SwiftUI

/// Monday to Friday against the clock. Classes that overlap share the width of the day.
struct WeekGrid: View {
  let schedule: SemesterSchedule
  @ScaledMetric(relativeTo: .caption2) private var hourHeight = 66
  @ScaledMetric(relativeTo: .caption2) private var axisWidth = 34

  var body: some View {
    let week = DayCode.allCases.map { (day: $0, blocks: WeekBlock.arrange(schedule.slots(on: $0))) }
    let colors = Color.courses(schedule.courses.map(\.code))
    let all = week.flatMap(\.blocks).map(\.slot)
    let first = (all.map(\.start).min() ?? 480) / 60
    let last = ((all.map(\.end).max() ?? 1020) + 59) / 60

    TimelineView(.everyMinute) { context in
      let now = Campus.clock(context.date)
      let today = currentDay(now)
      VStack(spacing: 6) {
        HStack(spacing: 0) {
          Color.clear.frame(width: axisWidth, height: 1)
          ForEach(DayCode.allCases, id: \.self) { day in
            Text(day.shortName)
              .font(.subheadline.weight(day == today ? .bold : .regular))
              .foregroundStyle(day == today ? .primary : .secondary)
              .frame(maxWidth: .infinity)
          }
        }
        .accessibilityHidden(true)
        HStack(alignment: .top, spacing: 0) {
          hourLabels(first, last)
          ForEach(week, id: \.day) { day, blocks in
            column(blocks, colors: colors, first: first, last: last, nowMinute: day == today ? Campus.minute(now) : nil)
              .accessibilityElement(children: .contain)
              .accessibilityLabel(day == today ? "\(day.fullName), today" : day.fullName)
          }
        }
        .background(alignment: .top) { gridLines(first, last) }
      }
      .padding(.trailing, 8)
      .padding(.leading, 4)
      .padding(.top, 4)
    }
  }

  /// Today's column, only while this semester is in session.
  private func currentDay(_ now: Date) -> DayCode? {
    let today = Campus.day(now)
    guard let start = schedule.startDate, let end = schedule.endDate, start <= today, today <= end else { return nil }
    let weekday = Campus.calendar.component(.weekday, from: now)
    return DayCode.allCases.first { $0.weekday == weekday }
  }

  private func height(_ minutes: Int) -> CGFloat { CGFloat(minutes) / 60 * hourHeight }

  private func hourLabels(_ first: Int, _ last: Int) -> some View {
    ZStack(alignment: .topTrailing) {
      Color.clear
      ForEach(first...last, id: \.self) { hour in
        Text(hour % 12 == 0 ? "12" : "\(hour % 12)")
          .font(.caption2.monospacedDigit())
          .foregroundStyle(.secondary)
          .frame(height: 16)
          .offset(y: height((hour - first) * 60) - 8)
      }
    }
    .padding(.trailing, 8)
    .frame(width: axisWidth, height: height((last - first) * 60))
    .accessibilityHidden(true)
  }

  private func gridLines(_ first: Int, _ last: Int) -> some View {
    ZStack(alignment: .top) {
      ForEach(first...last, id: \.self) { hour in
        Rectangle().fill(Color(.separator)).frame(height: 0.5).offset(y: height((hour - first) * 60))
      }
    }
    .padding(.leading, axisWidth)
    .accessibilityHidden(true)
  }

  private func column(_ blocks: [WeekBlock], colors: [String: Color], first: Int, last: Int, nowMinute: Int?) -> some View {
    GeometryReader { proxy in
      ForEach(blocks) { block in
        place(BlockFill(color: colors[block.slot.course.code] ?? .gray), block, in: proxy.size.width, first: first)
      }
      if let nowMinute, nowMinute >= first * 60, nowMinute <= last * 60 {
        Capsule().fill(Color.now)
          .frame(height: 2)
          .overlay(alignment: .leading) { Circle().fill(Color.now).frame(width: 9, height: 9).offset(x: -3) }
          .offset(y: height(nowMinute - first * 60) - 1)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
      // Text sits above the time line so it stays readable.
      ForEach(blocks) { block in
        place(NavigationLink(value: block.slot.route) { BlockLabel(slot: block.slot, isNarrow: block.lanes > 1) }.buttonStyle(.plain), block, in: proxy.size.width, first: first)
      }
    }
    .frame(maxWidth: .infinity)
    .frame(height: height((last - first) * 60))
  }

  private func place(_ view: some View, _ block: WeekBlock, in dayWidth: CGFloat, first: Int) -> some View {
    let width = dayWidth / CGFloat(block.lanes)
    return view
      .frame(width: max(width - 3, 0), height: max(height(block.slot.end - block.slot.start) - 2, 22))
      .offset(x: CGFloat(block.lane) * width + 1.5, y: height(block.slot.start - first * 60) + 1)
  }
}

private struct BlockFill: View {
  let color: Color
  var body: some View {
    ZStack(alignment: .leading) {
      Color(.systemBackground)
      color.opacity(0.2)
      color.frame(width: 3)
    }
    .clipShape(.rect(cornerRadius: 5))
    .accessibilityHidden(true)
  }
}

private struct BlockLabel: View {
  let slot: ClassSlot
  let isNarrow: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      ViewThatFits(in: .horizontal) {
        Text(slot.course.code).lineLimit(1)
        VStack(alignment: .leading, spacing: 0) {
          Text(slot.course.dept)
          Text(slot.course.number)
        }.lineLimit(1).minimumScaleFactor(0.6)
      }
      .fontWeight(.semibold)
      Text(slot.course.room.isEmpty ? "TBA" : slot.course.room).lineLimit(1).minimumScaleFactor(0.6)
    }
    .font(.caption2)
    .fontWidth(isNarrow ? .condensed : .standard)
    .padding(.leading, isNarrow ? 4 : 6)
    .padding(.trailing, isNarrow ? 0 : 3)
    .padding(.vertical, 4)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .clipped()
    .contentShape(.rect)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(slot.course.code), \(slot.course.title)")
    .accessibilityValue("\(ScheduleLogic.timeText(slot.start)) to \(ScheduleLogic.timeText(slot.end)), \(slot.course.roomText)")
  }
}

/// A class placed in one of the side-by-side lanes of its day.
struct WeekBlock: Identifiable {
  let slot: ClassSlot
  var lane: Int
  var lanes: Int
  var id: String { slot.id }

  /// Expects slots sorted by start time.
  static func arrange(_ slots: [ClassSlot]) -> [WeekBlock] {
    var result: [WeekBlock] = [], group: [WeekBlock] = [], laneEnds: [Int] = []
    func close() {
      result += group.map { WeekBlock(slot: $0.slot, lane: $0.lane, lanes: laneEnds.count) }
      group = []
      laneEnds = []
    }
    for slot in slots {
      if let end = laneEnds.max(), slot.start >= end { close() }
      let lane = laneEnds.firstIndex { $0 <= slot.start } ?? laneEnds.count
      if lane == laneEnds.count { laneEnds.append(slot.end) } else { laneEnds[lane] = slot.end }
      group.append(WeekBlock(slot: slot, lane: lane, lanes: 1))
    }
    close()
    return result
  }
}
