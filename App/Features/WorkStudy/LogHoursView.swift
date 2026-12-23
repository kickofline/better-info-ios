import InfoKit
import SwiftUI

/// Adds hours, or changes `entry` when one is passed.
struct LogHoursView: View {
  private enum Mode: String { case times, hours }
  private enum Phase { case editing, saving, saved, unconfirmed }
  private struct Problem: Equatable { var title: String; var message: String }

  let entry: WorkStudyEntry?

  @Environment(AppModel.self) private var model
  @Environment(Navigator.self) private var navigator
  @Environment(\.dismiss) private var dismiss
  @Environment(\.colorScheme) private var colorScheme
  @AppStorage("logHours.mode") private var savedMode = Mode.times
  @AppStorage("logHours.start") private var savedStart = 13 * 60
  @AppStorage("logHours.end") private var savedEnd = 15 * 60

  @State private var date: Date
  @State private var mode: Mode
  @State private var start = 0
  @State private var end = 0
  @State private var hoursInput: String
  @State private var phase = Phase.editing
  @State private var problem: Problem?
  @State private var isPrepared = false
  @State private var keyboardMovedAt = Date.distantPast
  @FocusState private var isTypingHours: Bool

  init(entry: WorkStudyEntry? = nil) {
    self.entry = entry
    _date = State(initialValue: entry?.date?.date(calendar: .info) ?? .now)
    _hoursInput = State(initialValue: entry?.hours.hoursText ?? "")
    _mode = State(initialValue: entry == nil ? .times : .hours)
  }

  private var store: WorkStudyStore { model.workStudy }
  private var day: CalendarDay { CalendarDay(date, calendar: .info) }
  private var isBusy: Bool { phase != .editing || store.isSubmitting }

  var body: some View {
    NavigationStack {
      Group {
        if phase == .unconfirmed { unconfirmed } else { form }
      }
      .navigationTitle(entry == nil ? "Log Hours" : "Edit Hours")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if phase != .unconfirmed {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() }.disabled(isBusy) }
        }
      }
    }
    .interactiveDismissDisabled(isBusy)
    .onAppear {
      guard !isPrepared else { return }
      isPrepared = true
      start = savedStart; end = savedEnd
      if entry == nil { mode = savedMode }
    }
    .task(id: day) { await loadEntries(around: day) }
  }

  // MARK: Form

  private var form: some View {
    ScrollViewReader { scroller in
      Form {
        if let problem {
          Section {
            Label {
              VStack(alignment: .leading, spacing: 2) {
                Text(problem.title).font(.headline)
                Text(problem.message)
              }
            } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red) }
          }
          .id("problem")
        }
        dateSection
        hoursSection
        totalSection
      }
      .disabled(isBusy)
      .scrollDismissesKeyboard(.interactively)
      .safeAreaInset(edge: .bottom) { saveButton }
      .onChange(of: isTypingHours) { keyboardMovedAt = .now }
      .onChange(of: problem) { if problem != nil { withAnimation { scroller.scrollTo("problem", anchor: .top) } } }
    }
  }

  private var dateSection: some View {
    Section {
      DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
      quickButtons {
        Button("Yesterday") { date = Calendar.info.date(byAdding: .day, value: -1, to: .now) ?? .now }
        Button("Today") { date = .now }
      }
      let others = sameDayEntries
      if !others.isEmpty {
        Label {
          Text(duplicateText(others)).font(.subheadline)
        } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
      } else if store.page.value == nil || store.page.error != nil || store.olderFailed, !store.page.isLoading {
        Text("Couldn't check whether you already have hours on this date.").font(.subheadline).foregroundStyle(.secondary)
      }
    }
  }

  private var hoursSection: some View {
    Section {
      Picker("Enter as", selection: Binding { mode } set: { change(to: $0) }) {
        Text("Start and End").tag(Mode.times)
        Text("Total Hours").tag(Mode.hours)
      }
      .pickerStyle(.segmented)
      switch mode {
      case .times:
        DatePicker("Start", selection: time($start), displayedComponents: .hourAndMinute)
        DatePicker("End", selection: time($end), displayedComponents: .hourAndMinute)
        if end < start { Text("Ends the next day").font(.subheadline).foregroundStyle(.secondary) }
        quickButtons {
          Button("−15 min") { end = wrap(end - 15) }.accessibilityLabel("End 15 minutes earlier")
          Button("+15 min") { end = wrap(end + 15) }.accessibilityLabel("End 15 minutes later")
          Button("End Now") { end = Self.minute(of: .now) }
        }
      case .hours:
        TextField("Hours, like 2.75", text: $hoursInput)
          .keyboardType(.decimalPad)
          .focused($isTypingHours)
          .font(.title2.monospacedDigit())
          .accessibilityLabel("Hours")
        quickButtons {
          Button("−0.25") { adjust(-0.25) }.accessibilityLabel("Subtract a quarter hour")
          Button("+0.25") { adjust(0.25) }.accessibilityLabel("Add a quarter hour")
          Button("+1") { adjust(1) }.accessibilityLabel("Add one hour")
        }
      }
    }
  }

  private var totalSection: some View {
    Section {
      LabeledContent("Total") { Text(hours?.hoursPhrase ?? "–").contentTransition(.numericText()) }
      if let rate = store.page.value?.totals.hourlyRate {
        LabeledContent("Estimated pay") { Text(hours?.payText(rate: rate) ?? "–").privacySensitive() }
      }
    } footer: {
      if mode == .times { Text("INFO records the total only, not your start and end times.") }
    }
    .monospacedDigit()
  }

  private func quickButtons(@ViewBuilder _ buttons: () -> some View) -> some View {
    let content = buttons()
    return ViewThatFits(in: .horizontal) {
      HStack { content.lineLimit(1).frame(maxWidth: .infinity) }
      VStack(alignment: .leading) { content }
    }
    .buttonStyle(.bordered)
  }

  private var saveButton: some View {
    VStack(spacing: 8) {
      if let hint { Text(hint).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center) }
      if isSaveOff { saveControl.buttonStyle(.plain).padding(.vertical, 10).background(Color(.systemGray5), in: .capsule) } else { saveControl.buttonStyle(.brandProminent) }
    }
    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    .padding(.horizontal)
    .padding(.vertical, 8)
    .background(.bar)
  }

  private var saveControl: some View {
    Button(action: save) {
      HStack(spacing: 8) {
        if phase == .saving { ProgressView().tint(saveTextColor) }
        if phase == .saved { Image(systemName: "checkmark") }
        Text(saveTitle).multilineTextAlignment(.center)
      }
      .font(.headline)
      .foregroundStyle(isSaveOff ? AnyShapeStyle(Color(.secondaryLabel)) : AnyShapeStyle(saveTextColor))
      .frame(maxWidth: .infinity, minHeight: 34)
    }
    .controlSize(.large)
    .disabled(isSaveOff)
    // Stays readable while saving. `save` ignores taps then too.
    .allowsHitTesting(phase == .editing)
  }

  private var isSaveOff: Bool { phase == .editing && (store.isSubmitting || hours == nil || isUnchanged) }
  /// The accent is a light purple in dark mode, where white text would be hard to read.
  private var saveTextColor: Color { colorScheme == .dark ? .black : .white }

  private var saveTitle: String {
    guard let hours else { return entry == nil ? "Add Hours" : "Save Change" }
    let what = "\(hours.hoursPhrase) for \(day.shortText)"
    switch phase {
    case .saving: return entry == nil ? "Adding \(what)" : "Changing to \(what)"
    case .saved: return entry == nil ? "Added \(what)" : "Changed to \(what)"
    default: return entry == nil ? "Add \(what)" : "Change to \(what)"
    }
  }

  // MARK: After an uncertain save

  private var unconfirmed: some View {
    let what = "\((hours ?? 0).hoursPhrase) for \(day.shortText)"
    return ScrollView {
      ContentUnavailableView {
        Label("Check before trying again", systemImage: "questionmark.circle")
      } description: {
        Text(entry == nil
          ? "INFO may have recorded \(what), but the app couldn't confirm it. Look for it in your list first. Adding it again could record it twice."
          : "INFO may have changed this entry to \(what), but the app couldn't confirm it. Look at your list before you edit it again.")
      } actions: {
        Button {
          navigator.tab = .hours
          dismiss()
          Task { await store.refresh() }
        } label: { Text("Check My Hours").foregroundStyle(saveTextColor) }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
      }
      .containerRelativeFrame(.vertical, alignment: .center) { height, _ in height * 0.8 }
    }
    .scrollBounceBehavior(.basedOnSize)
    .interactiveDismissDisabled()
  }

  // MARK: Values

  /// The exact amount that will be sent, or nil when it isn't valid.
  private var hours: Double? {
    let value: Double
    switch mode {
    case .times:
      guard start != end else { return nil }
      value = WorkStudyLogic.hours(from: Self.date(minute: start), to: Self.date(minute: end))
    case .hours:
      guard let typed = typedHours, abs((typed * 100).rounded() - typed * 100) < 0.0001 else { return nil }
      value = (typed * 100).rounded() / 100
    }
    return WorkStudyLogic.hoursRange.contains(value) ? value : nil
  }

  private var typedHours: Double? { Double(hoursInput.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) }

  private var isUnchanged: Bool {
    guard let entry, let hours else { return false }
    return entry.date == day && abs(entry.hours - hours) < 0.005
  }

  private var hint: String? {
    if isUnchanged, phase == .editing { return "Change the date or hours to save." }
    // The keyboard can push the full warning off the screen.
    if hours != nil, isTypingHours, !sameDayEntries.isEmpty { return "You already have hours on \(day.shortText)." }
    guard hours == nil else { return nil }
    if mode == .times { return "Start and end are the same time." }
    if hoursInput.isEmpty { return nil }
    if let typedHours, WorkStudyLogic.hoursRange.contains(typedHours) { return "Use at most two decimal places." }
    return "Enter between 0.01 and 25 hours."
  }

  private var sameDayEntries: [WorkStudyEntry] {
    guard phase == .editing || phase == .saving else { return [] }
    return store.existing(on: day).filter { entry == nil || $0.editHref != entry?.editHref }
  }

  private func duplicateText(_ others: [WorkStudyEntry]) -> String {
    let amounts = others.map(\.hours.hoursText).formatted(.list(type: .and))
    let unit = others.count == 1 && abs(others[0].hours - 1) < 0.005 ? "hour" : "hours"
    return "You already have \(amounts) \(unit) on \(day.shortText). " + (entry == nil ? "This will add another entry." : "This will be a separate entry.")
  }

  private func change(to new: Mode) {
    guard new != mode else { return }
    if new == .hours, let hours { hoursInput = hours.hoursText }
    mode = new
    isTypingHours = false
    if entry == nil { savedMode = new }
  }

  private func adjust(_ amount: Double) {
    let range = WorkStudyLogic.hoursRange
    let next = (typedHours ?? 0) + amount
    guard next > 0 else { return }
    hoursInput = min(max(next, range.lowerBound), range.upperBound).hoursText
  }

  // Times are minutes after midnight. The day they sit on only matters to the picker.
  private static func date(minute: Int) -> Date {
    Calendar.info.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: minute / 60, minute: minute % 60)) ?? .now
  }
  private static func minute(of date: Date) -> Int {
    let parts = Calendar.info.dateComponents([.hour, .minute], from: date)
    return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
  }
  private func wrap(_ minute: Int) -> Int { (minute + 1440) % 1440 }
  private func time(_ minute: Binding<Int>) -> Binding<Date> {
    Binding { Self.date(minute: minute.wrappedValue) } set: { minute.wrappedValue = Self.minute(of: $0) }
  }

  // MARK: Actions

  /// Loads far enough back to know whether the chosen date already has an entry.
  private func loadEntries(around day: CalendarDay) async {
    await store.page.load()
    while !Task.isCancelled, !store.isSubmitting, !store.isLoadingOlder, store.hasOlder,
      let oldest = store.entries.compactMap(\.date).min(), day <= oldest {
      await store.loadOlder()
      if store.olderFailed { return }
    }
  }

  private func save() {
    guard !isBusy, !isUnchanged, let hours else { return }
    // The keyboard slides this button up or down. Ignore a tap that was meant for whatever was there before.
    guard Date.now.timeIntervalSince(keyboardMovedAt) > 0.6 else { return }
    phase = .saving
    problem = nil
    isTypingHours = false
    let day = day
    Task {
      do {
        let outcome = if let entry { try await store.update(entry, day: day, hours: hours) } else { try await store.add(day: day, hours: hours) }
        switch outcome {
        case .saved: await finish()
        case .rejected(let message): fail("INFO didn't accept this", message)
        case .unconfirmed:
          phase = .unconfirmed
          UINotificationFeedbackGenerator().notificationOccurred(.warning)
          AccessibilityNotification.ScreenChanged().post()
        }
      } catch { fail("Nothing was sent", changeErrorText(error)) }
    }
  }

  private func finish() async {
    phase = .saved
    if mode == .times { savedStart = start; savedEnd = end }
    UINotificationFeedbackGenerator().notificationOccurred(.success)
    AccessibilityNotification.Announcement(saveTitle).post()
    try? await Task.sleep(for: .milliseconds(700))
    dismiss()
  }

  private func fail(_ title: String, _ message: String) {
    phase = .editing
    problem = Problem(title: title, message: message)
    UINotificationFeedbackGenerator().notificationOccurred(.error)
    AccessibilityNotification.Announcement("\(title). \(message)").post()
  }
}
