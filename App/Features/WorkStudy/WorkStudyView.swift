import InfoKit
import SwiftUI

struct WorkStudyView: View {
  private enum Filter: String, CaseIterable { case all = "All Hours", unpaid = "Unpaid", paid = "Paid" }
  private struct Notice { var title: String; var message: String }

  @Environment(AppModel.self) private var model
  @Environment(Navigator.self) private var navigator
  @State private var filter = Filter.all
  @State private var editing: WorkStudyEntry?
  @State private var confirming: WorkStudyEntry?
  @State private var deleting: String?
  @State private var notice: Notice?

  private var store: WorkStudyStore { model.workStudy }

  var body: some View {
    List {
      if let page = store.page.value {
        if store.page.error != nil { StaleNotice(updatedAt: store.page.updatedAt, error: store.page.error, path: Self.path) }
        ForEach(store.unverified) { UnverifiedSection(sent: $0) }
        if store.entries.isEmpty, page.totals == WorkStudyTotals() { empty(page) } else {
          UnpaidSection(totals: page.totals, entries: store.entries)
          AwardSection(totals: page.totals, entries: store.entries)
          entries
        }
        JobSection(totals: page.totals)
      }
    }
    .overlay {
      if store.page.value == nil {
        LoadingOrError(isLoading: store.page.isLoading, error: store.page.error, fallbackPath: Self.path) { await store.refresh() }
      }
    }
    .refreshable { await store.refresh() }
    .task { await store.page.load() }
    .navigationTitle("Hours")
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Menu("Show", systemImage: filter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
          Picker("Show", selection: $filter) { ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) } }
        }
        .disabled(store.entries.isEmpty)
      }
    }
    .sheet(item: $editing) { LogHoursView(entry: $0) }
    .onChange(of: store.isSubmitting) { _, busy in if !busy, filter == .paid { filter = .all } }
    .alert("Delete \(confirming?.hours.hoursPhrase ?? "") for \(confirming?.dayText ?? "")?", isPresented: present($confirming), presenting: confirming) { entry in
      Button("Delete", role: .destructive) { delete(entry) }
      Button("Cancel", role: .cancel) {}
    } message: { _ in Text("This removes the entry from INFO.") }
    .alert(notice?.title ?? "", isPresented: present($notice), presenting: notice) { _ in
      Button("OK", role: .cancel) {}
    } message: { Text($0.message) }
  }

  fileprivate static let path = "WS_STUHOURS.php?P3PROG=WS_STUHOURS"

  private func present<T>(_ item: Binding<T?>) -> Binding<Bool> {
    Binding { item.wrappedValue != nil } set: { if !$0 { item.wrappedValue = nil } }
  }

  // MARK: Entries

  private struct Week: Identifiable { var id: Date; var title: String; var entries: [WorkStudyEntry] }

  private var weeks: [Week] {
    let shown = store.entries.filter { filter == .all || ($0.status == .paid) == (filter == .paid) }
    let calendar = Calendar.info
    let byWeek = Dictionary(grouping: shown) { entry in entry.date.flatMap { calendar.dateInterval(of: .weekOfYear, for: $0.date(calendar: calendar))?.start } ?? .distantPast }
    let thisWeek = calendar.dateInterval(of: .weekOfYear, for: .now)?.start
    let lastWeek = thisWeek.flatMap { calendar.date(byAdding: .weekOfYear, value: -1, to: $0) }
    return byWeek.sorted { $0.key > $1.key }.map { start, entries in
      let title = start == thisWeek ? "This week" : start == lastWeek ? "Last week" : start == .distantPast ? "No date"
        : "Week of \(CalendarDay(start, calendar: calendar).monthDayText)"
      return Week(id: start, title: title, entries: entries.sorted { a, b in
        if let x = a.date, let y = b.date, x != y { return y < x }
        return a.index < b.index
      })
    }
  }

  @ViewBuilder private var entries: some View {
    let weeks = weeks
    if weeks.isEmpty {
      Section { Text(filter == .paid ? "No paid entries." : "Everything here has been paid.").foregroundStyle(.secondary) }
    }
    let oldest = store.hasOlder ? store.entries.last?.id : nil
    ForEach(weeks) { week in
      Section {
        ForEach(week.entries) { row($0) }
      } header: {
        // Older entries may belong to this week too, so its total isn't final.
        GroupHeader(title: week.title, hours: week.entries.reduce(0) { $0 + $1.hours }, isPartial: week.entries.contains { $0.id == oldest })
      }
    }
    if store.hasOlder {
      Section {
        Button { Task { await store.loadOlder() } } label: {
          HStack {
            Text(store.isLoadingOlder ? "Loading older entries" : "Load Older Entries")
            Spacer()
            if store.isLoadingOlder { ProgressView() }
          }
        }
        .disabled(store.isLoadingOlder || store.isSubmitting)
      } footer: { if store.olderFailed { Text("Couldn't load older entries. Try again.") } }
    }
  }

  private func row(_ entry: WorkStudyEntry) -> some View {
    let isDeleting = deleting != nil && deleting == entry.deleteHref
    return Button {
      if entry.editHref != nil { editing = entry }
      else if entry.deleteHref != nil { confirming = entry }
      else { notice = Notice(title: "This entry can't be changed", message: entry.lockedReason) }
    } label: { EntryRow(entry: entry, isDeleting: isDeleting) }
      .disabled(store.isSubmitting)
      .swipeActions(edge: .trailing, allowsFullSwipe: false) { if !store.isSubmitting { actions(entry) } }
      .contextMenu { if entry.canChange, !store.isSubmitting { actions(entry) } }
  }

  @ViewBuilder private func actions(_ entry: WorkStudyEntry) -> some View {
    if entry.deleteHref != nil {
      // Not a destructive role: that would animate the row away before the student confirms.
      Button("Delete", systemImage: "trash") { confirming = entry }.tint(.red)
    }
    if entry.editHref != nil { Button("Edit", systemImage: "pencil") { editing = entry }.tint(.brand) }
  }

  private func empty(_ page: WorkStudyPage) -> some View {
    Section {
      ContentUnavailableView {
        Label("No hours yet", systemImage: "clock")
      } description: { Text(page.message ?? "Hours you log will show up here.") } actions: {
        Button("Log Hours") { navigator.isLoggingHours = true }.buttonStyle(.brandProminent)
      }
    }
  }

  private func delete(_ entry: WorkStudyEntry) {
    guard deleting == nil, !store.isSubmitting else { return }
    deleting = entry.deleteHref
    let what = "\(entry.hours.hoursPhrase) for \(entry.dayText)"
    Task {
      defer { deleting = nil }
      do {
        switch try await store.delete(entry) {
        case .saved:
          UINotificationFeedbackGenerator().notificationOccurred(.success)
          AccessibilityNotification.Announcement("Deleted \(what)").post()
        case .rejected(let message): notice = Notice(title: "INFO didn't delete it", message: message)
        case .unconfirmed:
          notice = Notice(title: "Check this entry", message: "The app couldn't confirm that \(what) was deleted. Pull down to refresh the list and see if it's still there.")
        }
      } catch { notice = Notice(title: "Nothing was deleted", message: changeErrorText(error)) }
    }
  }
}

/// A change INFO never confirmed. Stays at the top until it's found or dismissed, so pay doesn't go missing or get added twice.
private struct UnverifiedSection: View {
  let sent: WorkStudyStore.Sent
  @Environment(AppModel.self) private var model
  @Environment(Navigator.self) private var navigator
  @State private var isChecking = false
  @State private var result: String?
  @State private var canDismiss = false

  private var store: WorkStudyStore { model.workStudy }
  private var what: String { "\(sent.hours.hoursPhrase) for \(sent.day.shortText)" }

  var body: some View {
    Section {
      Label {
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.headline)
          Text(result ?? "The app lost its connection before INFO answered. Check before you try again.").font(.subheadline).foregroundStyle(.secondary)
        }
      } icon: { Image(systemName: "questionmark.circle.fill").foregroundStyle(.orange) }
      .accessibilityElement(children: .combine)
      if canDismiss {
        Button("Dismiss") { withAnimation { store.dismiss(sent) } }
      } else {
        Button { check() } label: {
          HStack { Text(isChecking ? "Checking INFO" : "Check INFO"); Spacer(); if isChecking { ProgressView() } }
        }
        .disabled(isChecking || store.isSubmitting)
      }
    }
  }

  private var title: String {
    switch sent.kind {
    case .add: "\(what) may not be saved"
    case .change: "A change to \(what) may not be saved"
    case .delete: "\(what) may not be deleted"
    }
  }

  private func check() {
    isChecking = true
    Task {
      defer { isChecking = false }
      do {
        // When it is found, this section goes away.
        switch try await store.verify(sent) {
        case .found: return AccessibilityNotification.Announcement("INFO is up to date.").post()
        case .unclear:
          result = "The list on INFO is too long to be sure. Look for this date on INFO before you try again."
          canDismiss = true
          return
        case .missing: canDismiss = true
        }
        result = switch sent.kind {
        case .add: "INFO doesn't have it. You can log it again."
        case .change: "INFO still has the old entry. You can change it again."
        case .delete: "INFO still has it. You can delete it again."
        }
      } catch { result = "Couldn't check. \(changeErrorText(error))" }
    }
  }
}

private struct UnpaidSection: View {
  let totals: WorkStudyTotals
  let entries: [WorkStudyEntry]
  @Environment(AppModel.self) private var model
  @Environment(Navigator.self) private var navigator

  private var parts: [(status: WorkStudyEntry.Status, hours: Double)] {
    [WorkStudyEntry.Status.needsSignoff, .awaitingSupervisor, .awaitingPayroll].compactMap { status in
      let hours = entries.filter { $0.status == status }.reduce(0) { $0 + $1.hours }
      return hours > 0 ? (status, hours) : nil
    }
  }

  var body: some View {
    Section {
      VStack(alignment: .leading, spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          Text(totals.unpaidHours.hoursPhrase).font(.system(.largeTitle, weight: .bold)).contentTransition(.numericText())
          Group {
            if let rate = totals.hourlyRate, totals.unpaidHours > 0 { Text("Not paid yet, about \(totals.unpaidHours.payText(rate: rate))").privacySensitive() } else { Text("Not paid yet") }
          }
          .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        let parts = parts
        if !parts.isEmpty {
          ShareBar(parts: parts.map { ($0.status.color, $0.hours) }).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 4) {
            ForEach(parts, id: \.status) { part in
              HStack(spacing: 8) {
                Circle().fill(part.status.color).frame(width: 9, height: 9).accessibilityHidden(true)
                Text(part.status.text)
                Spacer()
                Text(part.hours.hoursText).foregroundStyle(.secondary)
              }
              .accessibilityElement(children: .combine)
            }
          }
          .font(.subheadline)
        }
      }
      .monospacedDigit()
      .padding(.vertical, 4)
      Button { navigator.isLoggingHours = true } label: { Text("Log Hours").font(.headline).frame(maxWidth: .infinity) }
        .buttonStyle(.brandProminent)
        .controlSize(.large)
        .disabled(model.workStudy.isSubmitting)
        .listRowSeparator(.hidden, edges: .top)
        .padding(.vertical, 4)
    }
  }
}

/// One bar split by share.
private struct ShareBar: View {
  let parts: [(color: Color, amount: Double)]
  var body: some View {
    GeometryReader { proxy in
      let total = parts.reduce(0) { $0 + $1.amount }, room = proxy.size.width - CGFloat(parts.count - 1) * 2
      HStack(spacing: 2) {
        ForEach(Array(parts.enumerated()), id: \.offset) { _, part in part.color.frame(width: max(room * part.amount / total, 0)) }
      }
    }
    .frame(height: 10)
    .clipShape(.capsule)
  }
}

private struct AwardSection: View {
  let totals: WorkStudyTotals
  let entries: [WorkStudyEntry]

  private var award: Double { totals.hoursPaid + totals.availableHours }

  /// Average over the last four weeks, when there were hours in at least two of them.
  private var weekly: Double? {
    let calendar = Calendar.info, now = Date.now
    guard let from = calendar.date(byAdding: .day, value: -28, to: now) else { return nil }
    let recent = entries.compactMap { entry in entry.date.map { (date: $0.date(calendar: calendar), hours: entry.hours) } }.filter { $0.date > from && $0.date <= now }
    guard Set(recent.map { calendar.component(.weekOfYear, from: $0.date) }).count >= 2 else { return nil }
    return recent.reduce(0) { $0 + $1.hours } / 4
  }

  var body: some View {
    if award > 0 {
      Section {
        VStack(alignment: .leading, spacing: 8) {
          Text(totals.hoursLeft >= 0 ? "\(totals.hoursLeft.hoursPhrase) left in your award" : "\((-totals.hoursLeft).hoursPhrase) over your award").font(.headline)
          ProgressView(value: min(max(award - totals.hoursLeft, 0), award), total: award).accessibilityHidden(true)
          Text("\((award - totals.hoursLeft).hoursText) of \(award.hoursPhrase) used").font(.subheadline).foregroundStyle(.secondary)
          if let pace { Text(pace).font(.subheadline).foregroundStyle(.secondary) }
        }
        .monospacedDigit()
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
      }
    }
  }

  private var pace: String? {
    guard let weekly, weekly >= 0.25, totals.hoursLeft > 0 else { return nil }
    let weeks = Int(totals.hoursLeft / weekly)
    let rate = "\(weekly.formatted(.number.precision(.fractionLength(0...1)))) hours a week"
    return weeks < 1 ? "Less than a week left at \(rate)" : "About \(weeks) \(weeks == 1 ? "week" : "weeks") at \(rate)"
  }
}

private struct JobSection: View {
  let totals: WorkStudyTotals
  var body: some View {
    Section("Your job") {
      if !totals.supervisor.isEmpty { LabeledContent("Supervisor", value: totals.supervisor) }
      if !totals.department.isEmpty { LabeledContent("Department", value: totals.department) }
      if let rate = totals.hourlyRate { LabeledContent("Hourly rate") { Text(Decimal(rate).moneyText).privacySensitive() } }
      NavigationLink("Pay dates", value: Route.workStudySummary)
      NavigationLink("Open on INFO", value: Route.web(title: "Work Study", path: WorkStudyView.path))
    }
  }
}

private struct GroupHeader: View {
  let title: String
  let hours: Double
  let isPartial: Bool
  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack { Text(title); Spacer(); total }
      VStack(alignment: .leading) { Text(title); total }
    }
    .accessibilityElement(children: .combine)
  }
  private var total: some View { Text(isPartial ? "\(hours.hoursPhrase) so far" : hours.hoursPhrase).monospacedDigit() }
}

private struct EntryRow: View {
  let entry: WorkStudyEntry
  let isDeleting: Bool

  var body: some View {
    HStack {
      VStack(alignment: .leading, spacing: 2) {
        Text(entry.dayText)
        Text(entry.status == .paid ? "Paid \(readableDate(entry.dateProcessed))" : entry.status.text).font(.subheadline).foregroundStyle(.secondary)
      }
      Spacer()
      if isDeleting { ProgressView() } else {
        Text(entry.hours.hoursText).monospacedDigit().foregroundStyle(.primary)
        Image(systemName: entry.canChange ? "chevron.forward" : "lock.fill")
          .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).frame(minWidth: 16)
      }
    }
    .contentShape(.rect)
    .foregroundStyle(Color.primary)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(entry.dayText), \(entry.hours.hoursPhrase), \(entry.status.text)\(isDeleting ? ", deleting" : "")")
    .accessibilityHint(entry.editHref != nil ? "Edits this entry" : entry.canChange ? "Deletes this entry" : "Locked. Explains why")
  }
}
