import InfoKit
import SwiftUI

private struct IndexEntry: Identifiable {
  var id: String { title }
  let title, icon: String
  let destination: PageDestination
  /// Other words a student might type to find it.
  var keywords = ""
}

private struct IndexGroup: Identifiable {
  var id: String { title }
  let title: String
  let entries: [IndexEntry]
}

struct MoreView: View {
  @Environment(AppModel.self) private var model
  @Environment(Navigator.self) private var navigator
  @State private var query = ""

  private static let groups: [IndexGroup] = [
    .init(title: "Campus", entries: [
      .init(title: "PO box", icon: "envelope", destination: .route(.postOffice), keywords: "mail post office combination package"),
      .init(title: "Wi-Fi", icon: "wifi", destination: .route(.wifi), keywords: "wireless internet network password wifi"),
      .init(title: "Dining", icon: "fork.knife", destination: .route(.dining), keywords: "flex bucks meals caf food balance stu.exposed"),
      .init(title: "Housing and chapel", icon: "bed.double", destination: .route(.housing), keywords: "room dorm residence hall roommate seat absences credits"),
      .init(title: "Profile", icon: "person.crop.circle", destination: .route(.profile), keywords: "address phone email emergency contacts"),
    ]),
    .init(title: "Academics", entries: [
      .init(title: "Finals", icon: "pencil.and.list.clipboard", destination: .route(.finals), keywords: "exam exams schedule test times"),
      .init(title: "Course listing", icon: "books.vertical", destination: .route(.courses), keywords: "courses class search seats sections register"),
      .init(title: "Grades", icon: "checkmark.seal", destination: .route(.grades), keywords: "midterm final"),
      .init(title: "Transcript", icon: "doc.text", destination: .route(.transcript), keywords: "gpa unofficial"),
      .init(title: "Degree plan", icon: "list.bullet.clipboard", destination: .route(.plans), keywords: "major minor requirements graduation audit"),
      .init(title: "Arts engagement", icon: "theatermasks", destination: .route(.academics), keywords: "honors events arts engagement series classification dean's list general academic"),
      .init(title: "Course substitutions", icon: "arrow.left.arrow.right", destination: .route(.substitutions), keywords: "subsheet"),
    ]),
    .init(title: "Money", entries: [
      .init(title: "Account balance", icon: "dollarsign.circle", destination: .route(.account), keywords: "bill owe credit statement housing deposit pay financial"),
      .init(title: "Pre-bill", icon: "doc.plaintext", destination: .route(.preBill), keywords: "tuition charges aid scholarships prebill"),
      .init(title: "Work-study summary", icon: "clock.badge.checkmark", destination: .route(.workStudySummary), keywords: "hours paid job award"),
    ]),
    .init(title: "Jobs", entries: [
      .init(title: "Job board", icon: "briefcase", destination: .route(.jobs), keywords: "campus jobs work internship employer"),
    ]),
    .init(title: "INFO and app", entries: [
      .init(title: "All INFO pages", icon: "square.grid.2x2", destination: .route(.allPages), keywords: "menu forms website"),
      .init(title: "Tab bar", icon: "dock.rectangle", destination: .route(.tabs), keywords: "customize tabs bottom rearrange"),
      .init(title: "Settings", icon: "gearshape", destination: .route(.settings), keywords: "sign out face id lock password about version"),
    ]),
  ]

  /// Screens that usually have their own tab. Listed when searching, or when their tab is gone.
  private static let tabs: [IndexEntry] = [
    .init(title: "Schedule", icon: "calendar", destination: .tab(.schedule), keywords: "classes class timetable"),
    .init(title: "Work-study hours", icon: "clock", destination: .tab(.hours), keywords: "log time timesheet"),
  ]

  /// The schedule and hours, when the student took them out of the tab bar.
  private var moved: [IndexEntry] {
    Self.tabs.filter { entry in
      guard case .tab(let tab) = entry.destination, !navigator.chosen.contains(tab) else { return false }
      return tab != .hours || model.workStudy.isOffered
    }
  }
  /// Leaves work study out for students without it. Searching still finds it.
  private func suits(_ entry: IndexEntry) -> Bool { entry.destination != .route(.workStudySummary) || model.workStudy.isOffered }

  private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

  var body: some View {
    List {
      if trimmed.isEmpty {
        if !moved.isEmpty { Section { ForEach(moved) { row($0) } } }
        ForEach(Self.groups) { group in Section(group.title) { ForEach(group.entries.filter(suits)) { row($0) } } }
      } else { results }
    }
    .navigationTitle("More")
    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search screens and INFO pages")
    .overlay { if !trimmed.isEmpty, screens.isEmpty, pages.isEmpty { emptySearch } }
    .task { await model.menu.load(maxAge: 86_400) }
  }

  private func row(_ entry: IndexEntry) -> some View {
    DestinationRow(destination: entry.destination) { Label(entry.title, systemImage: entry.icon) }
  }

  private var screens: [IndexEntry] {
    (Self.groups.flatMap(\.entries) + Self.tabs).filter { searchMatches(trimmed, in: [$0.title, $0.keywords]) }
  }

  /// INFO pages without a screen in the app, each listed once.
  private var pages: [DirectoryPage] {
    var seen = Set<String>()
    return (model.menu.value?.items ?? []).map(DirectoryPage.init).filter { !$0.isNative && $0.matches(trimmed) && seen.insert($0.key).inserted }
  }

  @ViewBuilder private var results: some View {
    if !screens.isEmpty { Section("In the app") { ForEach(screens) { row($0) } } }
    if !pages.isEmpty { Section("On INFO") { ForEach(pages) { PageRow(page: $0) } } }
  }

  @ViewBuilder private var emptySearch: some View {
    if model.menu.value == nil {
      if model.menu.isLoading { ProgressView("Loading INFO pages") } else {
        ContentUnavailableView {
          Label("INFO pages didn't load", systemImage: "exclamationmark.triangle")
        } description: { Text("Nothing in the app matches. \(model.menu.error?.localizedDescription ?? "")") } actions: {
          Button("Try Again") { Task { await model.menu.refresh() } }.buttonStyle(.brandProminent)
        }
      }
    } else { ContentUnavailableView.search(text: trimmed) }
  }
}
