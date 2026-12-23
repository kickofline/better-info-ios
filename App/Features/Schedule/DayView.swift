import InfoKit
import SwiftUI

/// One day against the clock, with the free time between classes.
struct DayView<Notice: View>: View {
  let schedules: [SemesterSchedule]
  @Binding var day: CalendarDay
  @ViewBuilder let notice: Notice
  @Environment(\.dynamicTypeSize) private var typeSize

  /// The same colors as the week view, which picks them within one semester.
  private func colors(_ slots: [ClassSlot]) -> [String: Color] {
    Color.courses(schedules.first { $0.semester == slots.first?.semester }?.courses.map(\.code) ?? [])
  }

  var body: some View {
    let slots = ClassSlot.on(day, in: schedules)
    VStack(spacing: 0) {
      WeekStrip(schedules: schedules, day: $day)
      Divider()
      if slots.isEmpty {
        ScrollView { DayEmpty(schedules: schedules, day: $day).containerRelativeFrame(.vertical) }
      } else if typeSize > .xLarge {
        List {
          notice
          Section(Campus.dayText(day)) {
            ForEach(slots) { slot in NavigationLink(value: slot.route) { ClassRow(slot: slot) } }
          }
        }
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            notice.padding(.horizontal)
            DayTimeline(slots: slots, colors: colors(slots), day: day)
          }
          .padding(.vertical, 16)
        }
      }
    }
  }
}

/// Seven days at a time. Swipe for other weeks.
private struct WeekStrip: View {
  let schedules: [SemesterSchedule]
  @Binding var day: CalendarDay
  @State private var week: Int?
  @Environment(\.colorScheme) private var colorScheme

  private var today: CalendarDay { Campus.day(Campus.clock()) }
  /// The Sunday a week starts on, counted from this week.
  private func sunday(_ week: Int) -> CalendarDay {
    let weekday = Campus.calendar.component(.weekday, from: today.date(calendar: Campus.calendar))
    return Campus.adding(week * 7 - (weekday - 1), to: today)
  }
  private func week(of day: CalendarDay) -> Int { Int((Double(Campus.days(from: sunday(0), to: day)) / 7).rounded(.down)) }

  var body: some View {
    ScrollView(.horizontal) {
      LazyHStack(spacing: 0) {
        ForEach(-52...52, id: \.self) { week in
          HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { offset in button(Campus.adding(offset, to: sunday(week))) }
          }
          .padding(.horizontal, 8)
          .containerRelativeFrame(.horizontal)
        }
      }
      .scrollTargetLayout()
    }
    .scrollTargetBehavior(.paging)
    .scrollIndicators(.hidden)
    .scrollPosition(id: $week)
    .frame(height: 68)
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    .onAppear { week = week(of: day) }
    .onChange(of: week) { old, new in
      guard let old, let new, new != week(of: day) else { return }
      day = Campus.adding((new - old) * 7, to: day)
    }
    .onChange(of: day) { if week(of: day) != week { withAnimation { week = week(of: day) } } }
  }

  private func button(_ that: CalendarDay) -> some View {
    let isSelected = that == day, isToday = that == today
    let count = ClassSlot.on(that, in: schedules).count, isOff = DaysOff.shared.contains(that)
    let onBrand: Color = colorScheme == .dark ? .black : .white
    let date = that.date(calendar: Campus.calendar)
    return Button { day = that } label: {
      VStack(spacing: 4) {
        Text(Campus.weekdayLetter(that)).font(.caption2).foregroundStyle(.secondary)
        Text("\(that.day)")
          .font(.body.weight(isToday || isSelected ? .bold : .regular))
          .strikethrough(isOff)
          .foregroundStyle(isSelected ? onBrand : isToday ? .brand : .primary)
          .frame(width: 34, height: 34)
          .background(isSelected ? Color.brand : .clear, in: .circle)
        Circle().fill(count > 0 ? Color.brand : .clear).frame(width: 5, height: 5)
      }
      .monospacedDigit()
      .frame(maxWidth: .infinity)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .id(date)
    .accessibilityLabel(Campus.dayText(that) + (isToday ? ", today" : ""))
    .accessibilityValue(isOff ? "Day off" : count == 0 ? "No classes" : "\(count) \(count == 1 ? "class" : "classes")")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

private struct DayEmpty: View {
  let schedules: [SemesterSchedule]
  @Binding var day: CalendarDay

  var body: some View {
    let isOff = DaysOff.shared.contains(day)
    let next = ClassSlot.nextDay(from: Campus.adding(1, to: day), in: schedules)
    ContentUnavailableView {
      Label(isOff ? "Day off" : "No classes", systemImage: "sun.max")
    } description: {
      Text(Campus.dayText(day))
    } actions: {
      if isOff { Button("Put Classes Back") { DaysOff.shared.set([day], off: false) }.buttonStyle(.bordered) }
      if let next { Button("Go to \(Campus.shortDayText(next.day))") { day = next.day }.buttonStyle(.bordered) }
    }
  }
}

private struct DayTimeline: View {
  let slots: [ClassSlot]
  let colors: [String: Color]
  let day: CalendarDay
  @ScaledMetric(relativeTo: .caption) private var hourHeight = 72
  @ScaledMetric(relativeTo: .caption) private var axisWidth = 48

  private func height(_ minutes: Int) -> CGFloat { CGFloat(minutes) / 60 * hourHeight }

  var body: some View {
    let first = (slots.map(\.start).min() ?? 480) / 60, last = ((slots.map(\.end).max() ?? 1020) + 59) / 60
    let blocks = WeekBlock.arrange(slots)
    TimelineView(.everyMinute) { context in
      let now = Campus.clock(context.date), minute = Campus.minute(now)
      let isToday = Campus.day(now) == day
      HStack(alignment: .top, spacing: 0) {
        ZStack(alignment: .topTrailing) {
          Color.clear
          ForEach(first...last, id: \.self) { hour in
            Text(Self.hourText(hour)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
              .frame(height: 16).offset(y: height((hour - first) * 60) - 8)
          }
        }
        .padding(.trailing, 8)
        .frame(width: axisWidth)
        .accessibilityHidden(true)
        GeometryReader { proxy in
          ForEach(first...last, id: \.self) { hour in
            Rectangle().fill(Color(.separator)).frame(height: 0.5).offset(y: height((hour - first) * 60)).accessibilityHidden(true)
          }
          ForEach(gaps, id: \.start) { gap in
            Text("\(Campus.durationText(gap.length)) free").font(.subheadline).foregroundStyle(.secondary)
              .padding(.horizontal, 6)
              .background(Color(.systemBackground))
              .frame(maxWidth: .infinity)
              .frame(height: height(gap.length))
              .offset(y: height(gap.start - first * 60))
              .accessibilitySortPriority(Double(-gap.start))
          }
          ForEach(blocks) { block in
            let width = proxy.size.width / CGFloat(block.lanes)
            NavigationLink(value: block.slot.route) { DayBlock(slot: block.slot, color: colors[block.slot.course.code] ?? .gray, isNow: isToday && block.slot.start <= minute && minute < block.slot.end) }
              .buttonStyle(.plain)
              .frame(width: max(width - 4, 0), height: max(height(block.slot.end - block.slot.start) - 2, 44))
              .offset(x: CGFloat(block.lane) * width, y: height(block.slot.start - first * 60) + 1)
              .accessibilitySortPriority(Double(-block.slot.start))
          }
          if isToday, minute >= first * 60, minute <= last * 60 {
            Capsule().fill(Color.now).frame(height: 2)
              .overlay(alignment: .leading) { Circle().fill(Color.now).frame(width: 10, height: 10).offset(x: -5) }
              .offset(y: height(minute - first * 60) - 1)
              .allowsHitTesting(false).accessibilityHidden(true)
          }
        }
        .accessibilityElement(children: .contain)
      }
      .frame(height: height((last - first) * 60))
      .padding(.trailing)
      .padding(.vertical, 8)
    }
  }

  /// Half an hour or more between classes.
  private var gaps: [(start: Int, length: Int)] {
    var result: [(start: Int, length: Int)] = [], end: Int?
    for slot in slots {
      if let end, slot.start - end >= 30 { result.append((end, slot.start - end)) }
      end = max(end ?? 0, slot.end)
    }
    return result
  }

  private static func hourText(_ hour: Int) -> String { "\(hour % 12 == 0 ? 12 : hour % 12) \(hour % 24 < 12 ? "AM" : "PM")" }
}

private struct DayBlock: View {
  let slot: ClassSlot
  let color: Color
  let isNow: Bool

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      color.frame(width: 4)
      ViewThatFits(in: .vertical) {
        VStack(alignment: .leading, spacing: 2) { top(lines: 2); time }.padding(.vertical, 8)
        VStack(alignment: .leading, spacing: 0) { top(lines: 1); time }.padding(.vertical, 5)
        top(lines: 1).padding(.vertical, 4)
      }
      .padding(.horizontal, 10)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background { ZStack { Color(.systemBackground); color.opacity(0.16) } }
    .clipShape(.rect(cornerRadius: 8))
    .contentShape(.rect)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(slot.title)\(isNow ? ", now" : "")")
    .accessibilityValue("\(ScheduleLogic.timeText(slot.start)) to \(ScheduleLogic.timeText(slot.end)), \(slot.course.roomText)")
  }

  private func top(lines: Int) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(slot.title).font(.headline).lineLimit(lines)
      Spacer(minLength: 4)
      Text(slot.course.roomText).font(.subheadline.weight(.semibold)).lineLimit(1).layoutPriority(1)
    }
  }
  private var time: some View {
    Text("\(ScheduleLogic.timeText(slot.start)) to \(ScheduleLogic.timeText(slot.end))").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
  }
}

/// INFO only lists a weekly pattern, so breaks and holidays are the student's to mark.
struct DaysOffView: View {
  @State private var first: Date
  @State private var last: Date
  @Environment(\.dismiss) private var dismiss
  /// Days. Longer than a summer.
  private static let longest = 120.0

  init(day: CalendarDay) {
    let date = day.date(calendar: Campus.calendar)
    _first = State(initialValue: date)
    _last = State(initialValue: date)
  }

  /// Runs of days in a row.
  private var runs: [[CalendarDay]] {
    DaysOff.shared.days.sorted().reduce(into: [[CalendarDay]]()) { runs, day in
      if let end = runs.last?.last, Campus.days(from: end, to: day) == 1 { runs[runs.count - 1].append(day) } else { runs.append([day]) }
    }
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          DatePicker("First day", selection: $first, displayedComponents: .date)
          DatePicker("Last day", selection: $last, in: first...first.addingTimeInterval(Self.longest * 86_400), displayedComponents: .date)
          Button("Mark as Off") {
            let start = Campus.day(first), count = max(Campus.days(from: start, to: Campus.day(last)), 0)
            withAnimation { DaysOff.shared.set((0...count).map { Campus.adding($0, to: start) }, off: true) }
          }
        } footer: { Text("INFO doesn't list breaks or holidays. Days you mark show no classes on Today, Schedule and your widgets.") }
        let runs = runs
        if !runs.isEmpty {
          Section("Days off") {
            ForEach(runs, id: \.self) { run in
              Text(run.count == 1 ? Campus.shortDayText(run[0]) : "\(Campus.shortDayText(run[0])) to \(Campus.shortDayText(run[run.count - 1]))")
                .swipeActions { Button("Remove", role: .destructive) { DaysOff.shared.set(run, off: false) } }
            }
            .onDelete { offsets in for i in offsets { DaysOff.shared.set(runs[i], off: false) } }
          }
        }
      }
      .environment(\.timeZone, Campus.calendar.timeZone)
      .onChange(of: first) { last = min(max(last, first), first.addingTimeInterval(Self.longest * 86_400)) }
      .navigationTitle("Days Off")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done", role: .confirm) { dismiss() } }
        if !runs.isEmpty { ToolbarItem(placement: .topBarLeading) { EditButton() } }
      }
    }
  }
}
