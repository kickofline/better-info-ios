import InfoKit
import SwiftUI

struct WorkStudyView: View {
  private enum Filter: String, CaseIterable { case all = "All", unpaid = "Unpaid", paid = "Paid" }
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
        if store.page.error != nil { StaleNotice(updatedAt: store.page.updatedAt, error: store.page.error) }
        HoursOverview(totals: page.totals)
        if store.entries.isEmpty { empty(page) } else { entries }
        Section { NavigationLink("Open on INFO", value: Route.web(title: "Work Study", path: Self.path)) }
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
        Button("Log Hours", systemImage: "plus") { navigator.isLoggingHours = true }.disabled(store.isSubmitting)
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

  private static let path = "WS_STUHOURS.php?P3PROG=WS_STUHOURS"

  private func present<T>(_ item: Binding<T?>) -> Binding<Bool> {
    Binding { item.wrappedValue != nil } set: { if !$0 { item.wrappedValue = nil } }
  }

  // MARK: Entries

  private struct EntryGroup: Identifiable { var id: String; var title: String; var entries: [WorkStudyEntry] }

  private var groups: [EntryGroup] {
    let newestFirst = store.entries.sorted { a, b in
      if let x = a.date, let y = b.date, x != y { return y < x }
      return a.index < b.index
    }
    var result: [EntryGroup] = []
    if filter != .paid {
      for status in [WorkStudyEntry.Status.needsSignoff, .awaitingSupervisor, .awaitingPayroll] {
        let matching = newestFirst.filter { $0.status == status }
        if !matching.isEmpty { result.append(.init(id: status.rawValue, title: status.text, entries: matching)) }
      }
    }
    if filter != .unpaid {
      let paid = Dictionary(grouping: newestFirst.filter { $0.status == .paid }, by: \.dateProcessed)
      let order = paid.keys.sorted { a, b in
        guard let x = CalendarDay(obu: a), let y = CalendarDay(obu: b) else { return a > b }
        return y < x
      }
      result += order.map { .init(id: "paid-" + $0, title: "Paid \(readableDate($0))", entries: paid[$0] ?? []) }
    }
    return result
  }

  @ViewBuilder private var entries: some View {
    Section {
      Picker("Show", selection: $filter) { ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) } }
        .pickerStyle(.segmented)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }
    let groups = groups
    if groups.isEmpty {
      Section { Text(filter == .paid ? "No paid entries." : "Everything here has been paid.").foregroundStyle(.secondary) }
    }
    let oldest = store.hasOlder ? store.entries.last?.id : nil
    ForEach(groups) { group in
      Section {
        ForEach(group.entries) { row($0) }
      } header: {
        // Older entries may belong to this group too, so its total isn't final.
        GroupHeader(title: group.title, hours: group.entries.reduce(0) { $0 + $1.hours }, isPartial: group.entries.contains { $0.id == oldest })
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

private struct HoursOverview: View {
  let totals: WorkStudyTotals
  @Environment(\.dynamicTypeSize) private var typeSize

  private var award: Double { totals.hoursPaid + totals.availableHours }

  var body: some View {
    if award > 0 || totals.unpaidHours > 0 {
      Section {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top))
        layout {
          figure("Unpaid hours", totals.unpaidHours.hoursText)
          if let rate = totals.hourlyRate { figure("Estimated pay", totals.unpaidHours.payText(rate: rate)).privacySensitive() }
        }
        .padding(.vertical, 4)
        if award > 0 {
          VStack(alignment: .leading, spacing: 8) {
            Text(totals.hoursLeft >= 0 ? "\(totals.hoursLeft.hoursPhrase) left in your award" : "\((-totals.hoursLeft).hoursPhrase) over your award")
            ProgressView(value: min(max(award - totals.hoursLeft, 0), award), total: award).accessibilityHidden(true)
            Text("\((award - totals.hoursLeft).hoursText) of \(award.hoursPhrase) used").font(.footnote).foregroundStyle(.secondary)
          }
          .padding(.vertical, 4)
          .accessibilityElement(children: .combine)
        }
      }
      .monospacedDigit()
    }
    Section {
      if !totals.supervisor.isEmpty || !totals.department.isEmpty || totals.hourlyRate != nil {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        layout {
          VStack(alignment: .leading, spacing: 2) {
            if !totals.supervisor.isEmpty { Text(totals.supervisor).accessibilityLabel("Supervisor, \(totals.supervisor)") }
            if !totals.department.isEmpty {
              Text(totals.department).font(.subheadline).foregroundStyle(.secondary).accessibilityLabel("Department, \(totals.department)")
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          if let rate = totals.hourlyRate { Text("\(Decimal(rate).moneyText) an hour").foregroundStyle(.secondary).privacySensitive() }
        }
        .accessibilityElement(children: .combine)
      }
      NavigationLink("Hours by pay date", value: Route.workStudySummary)
    }
  }

  private func figure(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(label).font(.subheadline).foregroundStyle(.secondary)
      Text(value).font(.title.weight(.semibold)).contentTransition(.numericText())
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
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
      Text(entry.dayText).foregroundStyle(.primary)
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
