import InfoKit
import SwiftUI

/// Hours the student logged lately, offered again as one tap.
struct RecentShift: Codable, Hashable {
  static let key = "logHours.recent"
  /// Minutes after midnight, or nil when only a total was entered.
  var start, end: Int?
  var hours: Double

  var text: String {
    guard let start, let end else { return hours.hoursPhrase }
    return "\(ScheduleLogic.timeText(start)) to \(ScheduleLogic.timeText(end))"
  }

  static func load() -> [RecentShift] {
    UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([RecentShift].self, from: $0) } ?? []
  }
  func remember() {
    let list = [self] + Self.load().filter { $0 != self }
    UserDefaults.standard.set(try? JSONEncoder().encode(Array(list.prefix(3))), forKey: Self.key)
  }
}

/// Adds hours, or changes `entry` when one is passed. `shift` fills the form in from a timed shift.
struct LogHoursView: View {
  private enum Mode: String { case times, hours }
  private enum Phase { case editing, saving, saved, unconfirmed }
  private struct Problem: Equatable { var title: String; var message: String }

  let entry: WorkStudyEntry?
  let shift: Shift?

  @Environment(AppModel.self) private var model
  @Environment(Navigator.self) private var navigator
  @Environment(\.dismiss) private var dismiss
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.dynamicTypeSize) private var typeSize

  @State private var date: Date
  @State private var mode: Mode
  @State private var start: Int
  @State private var end: Int
  @State private var isPastMidnight = false
  @State private var hoursInput: String
  @State private var recents = RecentShift.load()
  @State private var phase = Phase.editing
  @State private var problem: Problem?
  @State private var keyboardMovedAt = Date.distantPast
  @FocusState private var isTypingHours: Bool

  init(entry: WorkStudyEntry? = nil, shift: Shift? = nil) {
    self.entry = entry
    self.shift = shift
    let recent = RecentShift.load().first
    var mode = entry == nil && recent.map { $0.start != nil } ?? true ? Mode.times : .hours
    var start = recent?.start ?? 13 * 60, end = recent?.end ?? 15 * 60
    var hours = entry?.hours ?? (mode == .hours ? recent?.hours : nil)
    if let shift {
      // Rounded to quarter hours. The total comes from the real length, not from the rounded times.
      let length = Shift.rounded((shift.end ?? .now).timeIntervalSince(shift.start))
      start = min(Int((Double(Self.minute(of: shift.start)) / 15).rounded()) * 15, 1425)
      end = (start + Int(length * 60)) % 1440
      mode = length < 24 ? .times : .hours
      hours = length
    }
    _date = State(initialValue: entry?.date?.date(calendar: .info) ?? shift?.start ?? .now)
    _mode = State(initialValue: mode)
    _start = State(initialValue: start)
    _end = State(initialValue: end)
    // The clock saw the shift run past midnight. Remembered times need the student to say so.
    _isPastMidnight = State(initialValue: shift != nil && end < start)
    _hoursInput = State(initialValue: hours?.hoursText ?? "")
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
        totalSection
        dateSection
        hoursSection
      }
      .listSectionSpacing(.compact)
      .disabled(isBusy)
      .scrollDismissesKeyboard(.interactively)
      .safeAreaInset(edge: .bottom) { saveButton }
      .onChange(of: isTypingHours) { keyboardMovedAt = .now }
      .onChange(of: problem) { if problem != nil { withAnimation { scroller.scrollTo("problem", anchor: .top) } } }
    }
  }

  private var totalSection: some View {
    Section {
      VStack(alignment: .leading, spacing: 2) {
        if mode == .hours {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            TextField("0", text: $hoursInput)
              .keyboardType(.decimalPad)
              .focused($isTypingHours)
              .fixedSize()
              .accessibilityLabel("Hours")
            Text(hours == 1 ? "hour" : "hours").foregroundStyle(.secondary)
          }
          .font(.system(.largeTitle, weight: .bold))
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(.rect)
          .onTapGesture { isTypingHours = true }
        } else {
          Text(hours?.hoursPhrase ?? "Check times")
            .font(.system(.largeTitle, weight: .bold))
            .contentTransition(.numericText())
        }
        if let hours, let rate = store.page.value?.totals.hourlyRate {
          Text("About \(hours.payText(rate: rate))").foregroundStyle(.secondary).privacySensitive()
        }
      }
      .monospacedDigit()
      .listRowBackground(Color.clear)
      .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 4, trailing: 4))
    }
  }

  private var dateSection: some View {
    Section {
      if !typeSize.isAccessibilitySize { strip }
      DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
      let others = sameDayEntries
      if !others.isEmpty {
        warning(duplicateText(others))
      } else if entry == nil, store.unverified.contains(where: { $0.kind != .delete && $0.day == day }) {
        warning("INFO never confirmed the last change you made for this date. Check your list before adding more.")
      } else if store.page.value == nil || store.page.error != nil || store.olderFailed, !store.page.isLoading {
        Text("Couldn't check whether you already have hours on this date.").font(.subheadline).foregroundStyle(.secondary)
      }
    }
  }

  private func warning(_ text: String) -> some View {
    Label { Text(text).font(.subheadline) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
  }

  /// The last seven days, with the hours already on each.
  private var strip: some View {
    HStack(spacing: 2) {
      ForEach((0..<7).reversed(), id: \.self) { ago in
        let that = Calendar.info.date(byAdding: .day, value: -ago, to: .now) ?? .now
        let thatDay = CalendarDay(that, calendar: .info)
        let logged = store.existing(on: thatDay).reduce(0) { $0 + $1.hours }
        let isSelected = thatDay == day
        Button { date = that } label: {
          VStack(spacing: 3) {
            Text(that, format: .dateTime.weekday(.abbreviated)).font(.caption2).foregroundStyle(isSelected ? AnyShapeStyle(saveTextColor) : AnyShapeStyle(.secondary))
            Text("\(thatDay.day)").font(.body.weight(.semibold))
            Text(logged > 0 ? "\(logged.hoursText) h" : " ").font(.caption2).foregroundStyle(isSelected ? AnyShapeStyle(saveTextColor) : AnyShapeStyle(.brand))
          }
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.7)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 6)
          .foregroundStyle(isSelected ? saveTextColor : .primary)
          .background(isSelected ? Color.brand : .clear, in: .rect(cornerRadius: 10))
          .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(ago == 0 ? "Today" : ago == 1 ? "Yesterday" : thatDay.shortText)\(logged > 0 ? ", \(logged.hoursPhrase) logged" : "")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
  }

  private var hoursSection: some View {
    Section {
      if entry == nil, shift == nil, !recents.isEmpty { chips }
      switch mode {
      case .times:
        DatePicker("Start", selection: time($start), displayedComponents: .hourAndMinute)
        DatePicker("End", selection: time($end), displayedComponents: .hourAndMinute)
        if end < start { Toggle("Worked past midnight", isOn: $isPastMidnight) }
        quickButtons {
          Button("−15 min") { end = wrap(end - 15) }.accessibilityLabel("End 15 minutes earlier")
          Button("+15 min") { end = wrap(end + 15) }.accessibilityLabel("End 15 minutes later")
          Button("End Now") { end = Self.minute(of: .now) }
        }
      case .hours:
        quickButtons {
          Button("−0.25") { adjust(-0.25) }.accessibilityLabel("Subtract a quarter hour")
          Button("+0.25") { adjust(0.25) }.accessibilityLabel("Add a quarter hour")
          Button("+1") { adjust(1) }.accessibilityLabel("Add one hour")
        }
      }
      Button(mode == .times ? "Enter Total Hours Instead" : "Enter Start and End Instead") { change(to: mode == .times ? .hours : .times) }
    } footer: {
      if let shift, mode == .times {
        Text("From the shift you timed, \(shift.start.formatted(date: .omitted, time: .shortened)) to \((shift.end ?? .now).formatted(date: .omitted, time: .shortened)), rounded to 15 minutes. INFO records the total only.")
      } else if mode == .times { Text("INFO records the total only, not your start and end times.") }
    }
    .onChange(of: end < start) { _, isBefore in if !isBefore { isPastMidnight = false } }
  }

  private var chips: some View {
    ScrollView(.horizontal) {
      HStack {
        ForEach(recents, id: \.self) { recent in
          Button(recent.text) { use(recent) }.accessibilityHint("Fills in hours you logged before")
        }
      }
    }
    .scrollIndicators(.hidden)
    .buttonStyle(.bordered)
    .buttonBorderShape(.capsule)
    .foregroundStyle(.primary)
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
          navigator.show(.hours)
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
      // An end before the start is a mistake unless the student says the shift ran past midnight.
      guard end > start || (end < start && isPastMidnight) else { return nil }
      value = Double((end - start + 1440) % 1440) / 60
    case .hours:
      guard let typed = typedHours, abs((typed * 100).rounded() - typed * 100) < 0.0001 else { return nil }
      value = typed
    }
    let rounded = (value * 100).rounded() / 100
    return WorkStudyLogic.hoursRange.contains(rounded) ? rounded : nil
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
    if mode == .times { return start == end ? "Start and end are the same time." : "The end is before the start." }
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
    if new == .hours, let hours { hoursInput = hours.hoursText }
    mode = new
    isTypingHours = new == .hours && hoursInput.isEmpty
  }

  private func use(_ recent: RecentShift) {
    isTypingHours = false
    if let start = recent.start, let end = recent.end {
      mode = .times
      self.start = start; self.end = end
      isPastMidnight = end < start  // the student already confirmed that for these times
    } else {
      mode = .hours
      hoursInput = recent.hours.hoursText
    }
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
        let outcome = if let entry { try await store.update(entry, day: day, hours: hours) } else { try await store.add(day: day, hours: hours, shift: shift?.start) }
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
    if entry == nil, let hours { RecentShift(start: mode == .times ? start : nil, end: mode == .times ? end : nil, hours: hours).remember() }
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
