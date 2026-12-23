import InfoKit
import SwiftUI

struct TodayView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    TimelineView(.everyMinute) { context in
      let now = Campus.clock(context.date)
      List {
        if !hasNothing {
          if let stale { StaleNotice(updatedAt: stale.updatedAt, error: stale.error) }
          ClassesSections(now: now)
          WorkStudySection()
          QuickLookSection()
        }
      }
      .overlay {
        if hasNothing { LoadingOrError(isLoading: isLoading, error: model.schedule.error, retry: refresh) }
      }
      .navigationTitle(Campus.shortDayText(Campus.day(now)))
    }
    .refreshable { await refresh() }
    .task {
      await all([{ await model.schedule.load() }, { await model.workStudy.page.load() }, { await model.postOffice.load() }, { await model.profile.load() }])
    }
  }

  private func refresh() async {
    await all([model.schedule.refresh, model.workStudy.refresh, model.postOffice.refresh, model.profile.refresh])
  }

  private var isLoading: Bool {
    model.schedule.isLoading || model.workStudy.page.isLoading || model.postOffice.isLoading || model.profile.isLoading
  }

  /// Nothing saved and nothing loaded, so one message replaces a row per page.
  private var hasNothing: Bool {
    model.schedule.value == nil && model.workStudy.page.value == nil && model.postOffice.value == nil && model.profile.value == nil
  }

  /// The first page showing an older copy. One notice covers the whole screen.
  private var stale: (updatedAt: Date?, error: PortalError?)? {
    if model.schedule.value != nil, let error = model.schedule.error { return (model.schedule.updatedAt, error) }
    if model.workStudy.page.value != nil, let error = model.workStudy.page.error { return (model.workStudy.page.updatedAt, error) }
    if model.postOffice.value != nil, let error = model.postOffice.error { return (model.postOffice.updatedAt, error) }
    if model.profile.value != nil, let error = model.profile.error { return (model.profile.updatedAt, error) }
    return nil
  }

  private func all(_ work: [() async -> Void]) async {
    let tasks = work.map { job in Task { await job() } }
    for task in tasks { await task.value }
  }
}

/// A list row for a page that hasn't loaded: a spinner, or what went wrong.
private struct PendingRow: View {
  let title: String
  let isLoading: Bool
  let error: PortalError?
  let retry: () async -> Void

  var body: some View {
    if let error, !isLoading {
      VStack(alignment: .leading, spacing: 6) {
        Text("Couldn't load \(title)")
        Text(error.localizedDescription).font(.subheadline).foregroundStyle(.secondary)
        Button("Try Again") { Task { await retry() } }.buttonStyle(.borderless)
      }
    } else {
      HStack { Text("Loading \(title)").foregroundStyle(.secondary); Spacer(); ProgressView() }
    }
  }
}

// MARK: Classes

private struct ClassesSections: View {
  let now: Date
  @Environment(AppModel.self) private var model

  var body: some View {
    if let schedules = model.schedule.value {
      sections(schedules)
    } else {
      Section { PendingRow(title: "your classes", isLoading: model.schedule.isLoading, error: model.schedule.error) { await model.schedule.refresh() } }
    }
  }

  @ViewBuilder private func sections(_ schedules: [SemesterSchedule]) -> some View {
    let today = Campus.day(now), minute = Campus.minute(now)
    let slots = ClassSlot.on(today, in: schedules)
    let left = slots.filter { minute < $0.end }
    let current = left.filter { $0.start <= minute }
    let featured = current.isEmpty ? Array(left.prefix(1)) : current
    let later = left.filter { !featured.contains($0) }

    if !featured.isEmpty {
      Section {
        ForEach(featured) { slot in
          NavigationLink(value: slot.route) { FeaturedClass(slot: slot, minute: minute) }
        }
      }
      if !later.isEmpty {
        Section("Later today") {
          ForEach(later) { slot in NavigationLink(value: slot.route) { ClassRow(slot: slot) } }
        }
      }
    } else if let next = ClassSlot.nextDay(from: Campus.adding(1, to: today), in: schedules) {
      let starting = schedules.first { $0.semester == next.slots.first?.semester && ($0.startDate.map { today < $0 } ?? false) }
      Section {
        if let starting, let start = starting.startDate {
          Announcement(title: "\(starting.semester) starts \(Campus.distanceText(from: today, to: start))",
            detail: Campus.dayText(start))
        } else {
          Announcement(title: slots.isEmpty ? "No classes today" : "Done with classes today",
            detail: "Next class is \(Campus.distanceText(from: today, to: next.day)).")
        }
      }
      Section(starting == nil ? Campus.dayText(next.day) : "First classes, \(Campus.shortDayText(next.day))") {
        ForEach(next.slots) { slot in NavigationLink(value: slot.route) { ClassRow(slot: slot) } }
      }
    } else {
      Section {
        Announcement(title: slots.isEmpty ? "No classes today" : "Done with classes today",
          detail: "INFO doesn't list any upcoming classes for you.")
      }
    }
  }
}

private struct Announcement: View {
  let title: String
  let detail: String
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.title2.bold())
      Text(detail).foregroundStyle(.secondary)
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
  }
}

/// The class to walk to, or the one going on. The room is the biggest thing on the screen.
private struct FeaturedClass: View {
  let slot: ClassSlot
  let minute: Int

  private var isNow: Bool { slot.start <= minute }
  private var countdown: String {
    isNow ? "Now, ends in \(Campus.durationText(slot.end - minute))" : "Starts in \(Campus.durationText(slot.start - minute))"
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        if isNow { Circle().fill(Color.now).frame(width: 10, height: 10) }
        Text(countdown).font(.subheadline.weight(.semibold)).contentTransition(.numericText())
      }
      Text(slot.course.roomText).font(.largeTitle.bold())
      VStack(alignment: .leading, spacing: 2) {
        Text(slot.course.code).font(.headline)
        Text(slot.course.title)
        Text("\(ScheduleLogic.timeText(slot.start)) to \(ScheduleLogic.timeText(slot.end))").foregroundStyle(.secondary)
        if !slot.course.instructor.isEmpty { Text(slot.course.instructorName).foregroundStyle(.secondary) }
      }
      .font(.subheadline)
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
  }
}

// MARK: Work study

private struct WorkStudySection: View {
  @Environment(AppModel.self) private var model
  @Environment(Navigator.self) private var navigator
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let page = model.workStudy.page
    if let value = page.value {
      if value.totals != WorkStudyTotals() || !value.entries.isEmpty {
        Section("Work study") {
          Button { navigator.tab = .hours } label: {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
              figure(value.totals.unpaidHours, "Unpaid hours")
              figure(value.totals.hoursLeft, "Hours left")
            }
            .contentShape(.rect)
          }
          .buttonStyle(.plain)
          .accessibilityHint("Opens Hours")
          Button("Log Hours", systemImage: "plus") { navigator.isLoggingHours = true }
        }
      }
    } else {
      Section("Work study") {
        PendingRow(title: "your hours", isLoading: page.isLoading, error: page.error) { await page.refresh() }
      }
    }
  }

  private func figure(_ hours: Double, _ label: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(hours.hoursText).font(.title2.weight(.semibold).monospacedDigit())
      Text(label).font(.subheadline).foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(label), \(hours.hoursText)")
  }
}

// MARK: PO box and Wi-Fi

private struct QuickLookSection: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    Section("Quick look") {
      if let box = model.postOffice.value {
        NavigationLink(value: Route.postOffice) {
          SecretRow(title: box.number.isEmpty ? "PO box" : "PO box \(box.number)", secretName: "combination",
            value: box.combination.joined(separator: " - "))
        }
      } else {
        PendingRow(title: "your PO box", isLoading: model.postOffice.isLoading, error: model.postOffice.error) { await model.postOffice.refresh() }
      }
      if let wifi = model.profile.value?.wifi {
        NavigationLink(value: Route.wifi) {
          SecretRow(title: wifi.name.isEmpty ? "Wi-Fi" : "Wi-Fi: \(wifi.name)", secretName: "Wi-Fi password", value: wifi.passphrase, canCopy: true)
        }
      } else {
        PendingRow(title: "your Wi-Fi password", isLoading: model.profile.isLoading, error: model.profile.error) { await model.profile.refresh() }
      }
    }
  }
}

private struct SecretRow: View {
  let title: String
  let secretName: String
  let value: String
  var canCopy = false
  @State private var isRevealed = false

  var body: some View {
    HStack(spacing: 16) {
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.subheadline).foregroundStyle(.secondary)
        if value.isEmpty { Text("Not listed on INFO") } else { SecretText(value: value, isRevealed: $isRevealed) }
      }
      Spacer(minLength: 0)
      if !value.isEmpty {
        if canCopy, isRevealed { CopyButton(value: value).labelStyle(.iconOnly) }
        Button(isRevealed ? "Hide \(secretName)" : "Show \(secretName)", systemImage: isRevealed ? "eye.slash" : "eye") {
          withAnimation { isRevealed.toggle() }
        }
        .labelStyle(.iconOnly)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(.rect)
      }
    }
    .buttonStyle(.borderless)
  }
}
