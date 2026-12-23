import InfoKit
import SwiftUI
import UserNotifications

struct TodayView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    TimelineView(.everyMinute) { context in
      let now = Campus.clock(context.date)
      ScrollView {
        if !hasNothing {
          VStack(spacing: 12) {
            if let stale { StaleNotice(updatedAt: stale.updatedAt, error: stale.error, path: stale.path).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4) }
            ClassesCard(now: now)
            FinalsCard(now: now)
            CountdownOffer(now: now)
            ChapelCard()
            WorkStudyCard()
            FlexCard()
            let tiles = typeSize > .xLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            tiles { BoxTile(); WiFiTile() }.fixedSize(horizontal: false, vertical: true)
          }
          .padding(.horizontal)
          .padding(.bottom)
        }
      }
      .frame(maxWidth: .infinity)
      .background(Color(.systemGroupedBackground))
      .overlay {
        if hasNothing { LoadingOrError(isLoading: isLoading, error: model.schedule.error, retry: refresh) }
      }
      .navigationTitle(Campus.shortDayText(Campus.day(now)))
    }
    .refreshable { await refresh() }
    .task {
      await all([{ await model.schedule.load() }, { await model.workStudy.page.load() }, { await model.postOffice.load() }, { await model.profile.load() }, { await model.housing.load() }, { await model.dining.load() }])
    }
  }

  private func refresh() async {
    await all([model.schedule.refresh, model.workStudy.refresh, model.postOffice.refresh, model.profile.refresh, model.housing.refresh, { await model.dining.load(maxAge: 60) }])
  }

  private var isLoading: Bool {
    model.schedule.isLoading || model.workStudy.page.isLoading || model.postOffice.isLoading || model.profile.isLoading
  }

  /// Nothing saved and nothing loaded, so one message replaces a row per page.
  private var hasNothing: Bool {
    model.schedule.value == nil && model.workStudy.page.value == nil && model.postOffice.value == nil && model.profile.value == nil
  }

  /// The first page showing an older copy. One notice covers the whole screen.
  private var stale: (updatedAt: Date?, error: PortalError?, path: String)? {
    if model.schedule.value != nil, let error = model.schedule.error { return (model.schedule.updatedAt, error, "STUSCHED.php?P3PROG=STU_STUSCHED") }
    if model.workStudy.page.value != nil, let error = model.workStudy.page.error { return (model.workStudy.page.updatedAt, error, "WS_STUHOURS.php?P3PROG=WS_STUHOURS") }
    if model.postOffice.value != nil, let error = model.postOffice.error { return (model.postOffice.updatedAt, error, "USPSBOX.php?P3PROG=USPSBOX") }
    if model.profile.value != nil, let error = model.profile.error { return (model.profile.updatedAt, error, "STUPROFILE.php?P3PROG=STU_STUPROFILE") }
    return nil
  }

  private func all(_ work: [() async -> Void]) async {
    let tasks = work.map { job in Task { await job() } }
    for task in tasks { await task.value }
  }
}

/// A page that hasn't loaded: a spinner, or what went wrong.
private struct Pending: View {
  let title: String
  let isLoading: Bool
  let error: PortalError?
  var path: String?
  let retry: () async -> Void

  var body: some View {
    if let error, !isLoading {
      VStack(alignment: .leading, spacing: 6) {
        Text("Couldn't load \(title)")
        Text(error.localizedDescription).font(.subheadline).foregroundStyle(.secondary)
        if let path, error == .unreadable { NavigationLink("Open on INFO", value: Route.web(title: "INFO", path: path)) } else { Button("Try Again") { Task { await retry() } } }
      }
    } else {
      HStack { Text("Loading \(title)").foregroundStyle(.secondary); Spacer(); ProgressView() }
    }
  }
}

private struct Card<Content: View>: View {
  var fillsHeight = false
  @ViewBuilder let content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 12) { content }
      .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
      .padding(16)
      .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
  }
}

/// A tappable class inside a card.
private struct ClassLink<Label: View>: View {
  let slot: ClassSlot
  @ViewBuilder let label: Label
  var body: some View {
    NavigationLink(value: slot.route) {
      HStack(spacing: 8) {
        label.frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
      }
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
  }
}

// MARK: Classes

private struct ClassesCard: View {
  let now: Date
  @Environment(AppModel.self) private var model

  var body: some View {
    Card {
      if let schedules = model.schedule.value {
        content(schedules)
      } else {
        Pending(title: "your classes", isLoading: model.schedule.isLoading, error: model.schedule.error, path: "STUSCHED.php?P3PROG=STU_STUSCHED") { await model.schedule.refresh() }
      }
    }
  }

  @ViewBuilder private func content(_ schedules: [SemesterSchedule]) -> some View {
    let today = Campus.day(now), minute = Campus.minute(now)
    let slots = ClassSlot.on(today, in: schedules)
    let left = slots.filter { minute < $0.end }
    let current = left.filter { $0.start <= minute }
    let featured = current.isEmpty ? Array(left.prefix(1)) : current
    let later = left.filter { !featured.contains($0) }

    if !featured.isEmpty {
      ForEach(featured) { slot in ClassLink(slot: slot) { FeaturedClass(slot: slot, minute: minute) } }
      if !later.isEmpty { list("Later today", later) }
    } else {
      let done = DaysOff.shared.contains(today) ? "Day off" : slots.isEmpty ? "No classes today" : "Done with classes today"
      if let next = ClassSlot.nextDay(from: Campus.adding(1, to: today), in: schedules) {
        let starting = schedules.first { $0.semester == next.slots.first?.semester && ($0.startDate.map { today < $0 } ?? false) }
        if let starting, let start = starting.startDate {
          Announcement(title: "\(starting.semester) starts \(Campus.distanceText(from: today, to: start))", detail: Campus.dayText(start))
        } else {
          Announcement(title: done, detail: "Next \(next.slots.first?.isFinal == true ? "final" : "class") is \(Campus.distanceText(from: today, to: next.day)).")
        }
        list(starting == nil ? Campus.dayText(next.day) : "First classes, \(Campus.shortDayText(next.day))", next.slots)
      } else {
        Announcement(title: done, detail: "INFO doesn't list any upcoming classes for you.")
      }
    }
  }

  @ViewBuilder private func list(_ title: String, _ slots: [ClassSlot]) -> some View {
    Divider()
    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
    ForEach(slots) { slot in ClassLink(slot: slot) { ClassRow(slot: slot) } }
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
      Text(slot.course.roomText).font(.title.bold())
      VStack(alignment: .leading, spacing: 2) {
        Text(slot.title).font(.headline)
        Text(["\(ScheduleLogic.timeText(slot.start)) to \(ScheduleLogic.timeText(slot.end))", slot.course.instructorName].filter { !$0.isEmpty }.joined(separator: " · "))
          .foregroundStyle(.secondary)
      }
      .font(.subheadline)
    }
    .accessibilityElement(children: .combine)
  }
}

/// From two weeks before finals until the last one.
private struct FinalsCard: View {
  let now: Date
  @Environment(AppModel.self) private var model

  var body: some View {
    let today = Campus.day(now)
    if let schedule = ScheduleLogic.current(model.schedule.value ?? [], on: today), let exams = ExamSchedule.covering(schedule) {
      let left = ClassSlot.finals(schedule, exams).filter { $0.day >= today }
      if let first = left.first, let start = exams.days.first, Campus.days(from: today, to: start) <= 14 {
        NavigationLink(value: Route.finals) {
          Card {
            HStack {
              VStack(alignment: .leading, spacing: 2) {
                Text(today < start ? "Finals start \(Campus.distanceText(from: today, to: start))" : "\(left.count) \(left.count == 1 ? "final" : "finals") left").font(.headline)
                Text("\(first.slot.course.title), \(Campus.shortDayText(first.day)) at \(ScheduleLogic.timeText(first.slot.start))").font(.subheadline).foregroundStyle(.secondary)
              }
              Spacer(minLength: 0)
              Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
          }
        }
        .buttonStyle(.plain)
      }
    }
  }
}

/// Offers the class countdown once. It stays off unless the student turns it on here or in Settings.
private struct CountdownOffer: View {
  let now: Date
  @Environment(AppModel.self) private var model
  @AppStorage("alerts.offered") private var isAnswered = false

  var body: some View {
    if !isAnswered, !Alerts.shared.countsDown, ClassSlot.nextDay(from: Campus.day(now), in: model.schedule.value ?? []) != nil {
      Card {
        VStack(alignment: .leading, spacing: 4) {
          Text("Count down to class?").font(.headline)
          Text("Get a notification 15 minutes before each class, with a countdown on your Lock Screen until it ends.").font(.subheadline).foregroundStyle(.secondary)
        }
        HStack(spacing: 10) {
          Button { withAnimation { isAnswered = true } } label: { Text("Not Now").font(.headline).frame(maxWidth: .infinity) }.buttonStyle(.bordered)
          Button { withAnimation { isAnswered = true }; Task { await Alerts.shared.setCountsDown(true) } } label: { Text("Turn On").font(.headline).frame(maxWidth: .infinity) }.buttonStyle(.brandProminent)
        }
        .controlSize(.large)
      }
    }
  }
}

private struct ChapelCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    if let housing = model.housing.value, !housing.chapelSeat.isEmpty {
      NavigationLink(value: Route.housing) {
        Card {
          HStack {
            Text("Chapel seat").foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(housing.chapelSeatText).font(.headline).monospacedDigit()
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
          }
        }
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .combine)
    }
  }
}

// MARK: Work study

private struct WorkStudyCard: View {
  @Environment(AppModel.self) private var model
  @Environment(Navigator.self) private var navigator
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var isDiscarding = false

  private var clock: ShiftClock { .shared }

  var body: some View {
    let page = model.workStudy.page
    if let shift = clock.current {
      Card {
        if model.workStudy.isUnverified(shift) {
          Text("INFO never confirmed the hours from your last shift.").font(.headline)
          Button { navigator.show(.hours) } label: { wide("Check My Hours") }.buttonStyle(.brandProminent).controlSize(.large)
        } else if let end = shift.end { ended(shift, end) } else { running(shift) }
      }
        .confirmationDialog("Discard this shift?", isPresented: $isDiscarding, titleVisibility: .visible) {
          Button("Discard Shift", role: .destructive) { Task { await clock.clear() } }
        } message: { Text("The time won't be added to INFO.") }
    } else if let value = page.value {
      if model.workStudy.isOffered { Card { idle(value.totals) } }
    } else if model.workStudy.isOffered {
      Card { Pending(title: "your hours", isLoading: page.isLoading, error: page.error) { await page.refresh() } }
    }
  }

  @ViewBuilder private func idle(_ totals: WorkStudyTotals) -> some View {
    Button { navigator.show(.hours) } label: {
      let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 0))
      layout {
        figure(totals.unpaidHours, "Unpaid hours")
        figure(totals.hoursLeft, "Hours left")
      }
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityHint("Opens Hours")
    if !model.workStudy.unverified.isEmpty {
      Button("A change to your hours needs checking", systemImage: "questionmark.circle.fill") { navigator.show(.hours) }.font(.subheadline)
    }
    pair {
      Button { startShift() } label: { wide("Start Shift") }.buttonStyle(.bordered)
      Button { navigator.isLoggingHours = true } label: { wide("Log Hours") }.buttonStyle(.brandProminent)
    }
  }

  @ViewBuilder private func running(_ shift: Shift) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 6) {
        Circle().fill(Color.now).frame(width: 10, height: 10).accessibilityHidden(true)
        Text("On shift since \(shift.start.formatted(date: .omitted, time: .shortened))").font(.subheadline.weight(.semibold))
      }
      Text(shift.start, style: .timer).font(.title.bold().monospacedDigit())
    }
    .accessibilityElement(children: .combine)
    pair {
      Button { isDiscarding = true } label: { wide("Discard") }.buttonStyle(.bordered)
      Button { Task { await clock.end(); navigator.isLoggingShift = true } } label: { wide("End Shift") }.buttonStyle(.brandProminent)
    }
  }

  @ViewBuilder private func ended(_ shift: Shift, _ end: Date) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("Shift not added yet").font(.subheadline.weight(.semibold))
      Text(Shift.rounded(end.timeIntervalSince(shift.start)).hoursPhrase).font(.title.bold())
      Text("\(CalendarDay(shift.start, calendar: .info).shortText), \(shift.start.formatted(date: .omitted, time: .shortened)) to \(end.formatted(date: .omitted, time: .shortened))")
        .font(.subheadline).foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .combine)
    pair {
      Button { isDiscarding = true } label: { wide("Discard") }.buttonStyle(.bordered)
      Button { navigator.isLoggingShift = true } label: { wide("Add Hours") }.buttonStyle(.brandProminent)
    }
  }

  private func startShift() {
    Task {
      await clock.start()
      // For the reminder to end the shift.
      if (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true { await clock.remind() }
    }
  }

  private func pair(@ViewBuilder _ buttons: () -> some View) -> some View {
    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
    return layout { buttons() }.controlSize(.large)
  }
  private func wide(_ title: String) -> some View { Text(title).font(.headline).frame(maxWidth: .infinity) }

  private func figure(_ hours: Double, _ label: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(hours.hoursText).font(.title2.bold().monospacedDigit())
      Text(label).font(.subheadline).foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(label), \(hours.hoursText)")
  }
}

// MARK: Flex Bucks

/// Only for students who connected dining.
private struct FlexCard: View {
  @Environment(AppModel.self) private var model
  @Environment(Navigator.self) private var navigator
  var body: some View {
    if let dining = model.dining.dining, dining.hasPlan, let flex = dining.flex {
      Button { navigator.open(.dining) } label: {
        Card {
          HStack(alignment: .firstTextBaseline) {
            Text(flex.balance, format: .currency(code: "USD")).font(.title2.bold().monospacedDigit())
            Text("Flex Bucks").foregroundStyle(.secondary)
            Spacer(minLength: 0)
          }
          ProgressView(value: flex.share).accessibilityHidden(true)
          if let over = model.dining.report?.overText { Text(over).font(.subheadline).foregroundStyle(.secondary) }
          if let week = flex.weekText { Text(week).font(.subheadline.weight(.semibold)).monospacedDigit() }
          if let out = flex.runs_out { Text("Runs out on \(out) at your pace").font(.subheadline).foregroundStyle(.secondary) }
        }
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .combine)
      .accessibilityHint("Opens Dining")
    }
  }
}

// MARK: PO box and Wi-Fi

private struct BoxTile: View {
  @Environment(AppModel.self) private var model
  @State private var isRevealed = false

  var body: some View {
    Card(fillsHeight: true) {
      if let box = model.postOffice.value {
        NavigationLink(value: Route.postOffice) { TileTitle(text: box.number.isEmpty ? "PO box" : "PO box \(box.number)", detail: "Combination") }.buttonStyle(.plain)
        Spacer(minLength: 0)
        if box.combination.isEmpty { Text("Not listed on INFO").foregroundStyle(.secondary) } else {
          SecretText(value: box.combination.joined(separator: " - "), font: .body.monospaced().weight(.semibold), isRevealed: $isRevealed).lineLimit(1).minimumScaleFactor(0.7)
          Button { withAnimation { isRevealed.toggle() } } label: { Label(isRevealed ? "Hide" : "Show", systemImage: isRevealed ? "eye.slash" : "eye").frame(maxWidth: .infinity, minHeight: 22) }
            .buttonStyle(.bordered)
            .accessibilityLabel(isRevealed ? "Hide combination" : "Show combination")
        }
      } else {
        Pending(title: "your PO box", isLoading: model.postOffice.isLoading, error: model.postOffice.error, path: "USPSBOX.php?P3PROG=USPSBOX") { await model.postOffice.refresh() }
      }
    }
  }
}

private struct WiFiTile: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    Card(fillsHeight: true) {
      if let wifi = model.profile.value?.wifi {
        NavigationLink(value: Route.wifi) { TileTitle(text: "Wi-Fi", detail: wifi.name.isEmpty ? "Password" : wifi.name) }.buttonStyle(.plain)
        Spacer(minLength: 0)
        if wifi.passphrase.isEmpty { Text("Not listed on INFO").foregroundStyle(.secondary) } else {
          SecretText(value: wifi.passphrase, font: .body.monospaced().weight(.semibold), isRevealed: .constant(false)).lineLimit(1)
          CopyButton(value: wifi.passphrase, isWide: true).buttonStyle(.bordered).accessibilityHint("Copies the Wi-Fi password")
        }
      } else {
        Pending(title: "your Wi-Fi password", isLoading: model.profile.isLoading, error: model.profile.error, path: "STUPROFILE.php?P3PROG=STU_STUPROFILE") { await model.profile.refresh() }
      }
    }
  }
}

private struct TileTitle: View {
  let text: String
  let detail: String
  var body: some View {
    HStack(alignment: .top) {
      VStack(alignment: .leading, spacing: 2) {
        Text(text).font(.headline).lineLimit(1)
        Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer(minLength: 0)
      Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).padding(.top, 4).accessibilityHidden(true)
    }
    .contentShape(.rect)
    .accessibilityElement(children: .combine)
  }
}
