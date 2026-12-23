import SwiftUI

/// Flex Bucks, meals and recent purchases. Shows setup until it's connected.
struct DiningView: View {
  @Environment(AppModel.self) private var model
  @State private var isDisconnecting = false
  @State private var isAddingGuest = false

  private var store: DiningStore { model.dining }

  var body: some View {
    Group {
      if let dining = store.dining { numbers(dining) } else { DiningSetup(isAddingGuest: $isAddingGuest) }
    }
    .navigationTitle("Dining")
    .toolbar {
      if store.link != nil {
        ToolbarItem(placement: .primaryAction) {
          Menu("Options", systemImage: "ellipsis") {
            Link("Open stu.exposed", destination: DiningStore.live)
            Button("Disconnect Dining", systemImage: "xmark.circle", role: .destructive) { isDisconnecting = true }
          }
        }
      }
    }
    .confirmationDialog("Disconnect dining?", isPresented: $isDisconnecting, titleVisibility: .visible) {
      Button("Disconnect", role: .destructive) { store.forget() }
    }
    .sheet(isPresented: $isAddingGuest) { FlexGuestView() }
    .task { await store.load() }
  }

  private func numbers(_ dining: DiningReport.Dining) -> some View {
    List {
      notice
      if dining.hasPlan { if let flex = dining.flex { FlexSection(flex: flex, over: store.report?.overText) } } else {
        Section {
          VStack(alignment: .leading, spacing: 4) {
            Text("No dining plan right now").font(.headline)
            Text("It shows up here when your next one starts.").foregroundStyle(.secondary)
          }
          .padding(.vertical, 4)
          .accessibilityElement(children: .combine)
        }
      }
      ForEach(dining.meals, id: \.name) { meal in
        Section {
          VStack(alignment: .leading, spacing: 2) {
            Text("\(meal.left) \(meal.left == 1 ? "meal" : "meals") left\(meal.weekly ? " this week" : "")").font(.title2.bold())
            Text(meal.name).foregroundStyle(.secondary)
          }
          .accessibilityElement(children: .combine)
        }
      }
      ForEach(days(dining.recent), id: \.day) { group in
        Section(group.day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())) {
          ForEach(Array(group.events.enumerated()), id: \.offset) { _, event in EventRow(event: event.event, date: event.date) }
        }
      }
      if let updated = store.report?.updatedAt {
        Section {} footer: { Text("Updated \(updated, format: .relative(presentation: .named))") }
      }
    }
    .refreshable { await store.refresh() }
  }

  @ViewBuilder private var notice: some View {
    if store.status == .disconnected {
      Section {
        Text("Flex Bucks got disconnected. These numbers are old.")
        Button(store.isConnecting ? "Connecting" : "Connect Again") { Task { await store.connect(model); isAddingGuest = store.guestEmail != nil } }.disabled(store.isConnecting)
      }
    } else if let text = store.problem ?? store.report?.problemText {
      Label(text, systemImage: "exclamationmark.triangle").font(.footnote)
    }
  }

  private func days(_ events: [DiningReport.Event]) -> [(day: Date, events: [(event: DiningReport.Event, date: Date)])] {
    let dated = events.compactMap { event in event.date.map { (event: event, date: $0) } }
    return Dictionary(grouping: dated) { Campus.calendar.startOfDay(for: $0.date) }.sorted { $0.key > $1.key }.map { ($0.key, $0.value) }
  }
}

private struct FlexSection: View {
  let flex: DiningReport.Flex
  /// The semester and day these numbers are from, once it's over.
  var over: String?

  var body: some View {
    Section {
      VStack(alignment: .leading, spacing: 10) {
        Text(flex.balance, format: .currency(code: "USD")).font(.system(.largeTitle, weight: .bold)).monospacedDigit().contentTransition(.numericText())
        ProgressView(value: flex.share).accessibilityHidden(true)
        Text("left of \(flex.started_with.formatted(.currency(code: "USD"))) in Flex Bucks").foregroundStyle(.secondary)
      }
      .padding(.vertical, 4)
      .accessibilityElement(children: .combine)
      if let over { Text(over) } else if let pace { Text(pace) }
    }
    if let text = flex.weekText, let budget = flex.week_budget {
      Section {
        VStack(alignment: .leading, spacing: 10) {
          Text(text).font(.title2.bold()).monospacedDigit()
          ProgressView(value: flex.weekShare).accessibilityHidden(true)
          Text("of \(budget.formatted(.currency(code: "USD"))) to stay on track").foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
      }
    }
  }

  private var pace: String? {
    if let out = flex.ran_out { return "Ran out on \(out)" }
    guard let weekly = flex.pace_per_week, weekly > 0 else { return nil }
    let spend = "About \(weekly.formatted(.currency(code: "USD").precision(.fractionLength(0)))) a week"
    if let out = flex.runs_out { return "\(spend), runs out \(out)" }
    if let left = flex.projected_left, let end = flex.end {
      return "\(spend), \(left.formatted(.currency(code: "USD").precision(.fractionLength(0)))) left on \(end)"
    }
    return spend
  }
}

private struct EventRow: View {
  let event: DiningReport.Event
  let date: Date
  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(event.place == "the Caf" ? "The Caf" : event.place)
        if !event.items.isEmpty { Text(event.items.joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
      }
      Spacer(minLength: 0)
      VStack(alignment: .trailing, spacing: 2) {
        Text(event.amount.map { $0.formatted(.currency(code: "USD")) } ?? "1 meal").monospacedDigit()
        Text(date, format: Campus.time).font(.subheadline).foregroundStyle(.secondary)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

private struct DiningSetup: View {
  @Binding var isAddingGuest: Bool
  @Environment(AppModel.self) private var model
  private var store: DiningStore { model.dining }

  var body: some View {
    ScrollView {
      ContentUnavailableView {
        Label(title, systemImage: "fork.knife")
      } description: { if let detail { Text(detail) } } actions: {
        VStack(spacing: 14) {
          if store.isConnecting || store.status == .loading { ProgressView() } else if store.guestEmail != nil {
            Button("Continue Setup") { isAddingGuest = true }.buttonStyle(.brandProminent).controlSize(.large)
          } else {
            Button("Connect Dining") { Task { await store.connect(model); isAddingGuest = store.guestEmail != nil } }
              .buttonStyle(.brandProminent).controlSize(.large)
          }
          if let problem = store.problem ?? store.report?.problemText { Text(problem).font(.subheadline).foregroundStyle(.secondary) }
        }
      }
      .containerRelativeFrame(.vertical) { height, _ in height * 0.8 }
    }
    .scrollBounceBehavior(.basedOnSize)
  }

  private var title: String {
    if store.isConnecting { return "Connecting" }
    return switch store.status {
    case .loading: "Reading your Flex Bucks"
    case .waiting: "One step left"
    default: "Flex Bucks and meals"
    }
  }
  private var detail: String? { store.status == .waiting ? "Add stu.exposed as a guest on Flex Bucks." : nil }
}

extension DiningReport {
  var problemText: String? {
    guard status == .error || status == .disconnected else { return nil }
    return switch error {
    case "busy": "Flex Bucks is busy. Try again in 15 minutes."
    case "no_accounts": "In Flex Bucks, check View Statement and View Balances for the guest."
    case "login_failed": "Flex Bucks got disconnected. Connect again."
    default: "Couldn't read Flex Bucks. Try again soon."
    }
  }
}

extension DiningReport.Event {
  /// Campus time, like "2026-10-03T12:05".
  var date: Date? {
    let parts = at.split { !$0.isNumber }.compactMap { Int($0) }
    guard parts.count >= 5 else { return nil }
    return Campus.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4]))
  }
}
