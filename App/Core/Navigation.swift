import InfoKit
import SwiftUI

/// Every pushable screen. Any feature can link to another with `NavigationLink(value: Route.wifi)`.
enum Route: Hashable {
  case postOffice, wifi, housing, profile
  case grades, transcript, plans, plan(DegreePlanSummary), academics, substitutions
  case account, preBill, jobs
  case workStudySummary
  case schedule, hours, finals, tabs
  case course(CourseOffering), scheduledCourse(ScheduledCourse, semester: String)
  case allPages, settings
  case dining, courses
  case web(title: String, path: String)
}

enum AppTab: String, CaseIterable {
  case today, schedule, hours, dining, courses, grades, plans, poBox, wifi, account, jobs, more

  /// What a student can put between Today and More. Five tabs fit.
  static let choices = allCases.filter { $0 != .today && $0 != .more }
  static let room = 3

  var title: String {
    switch self {
    case .today: "Today"; case .schedule: "Schedule"; case .hours: "Hours"; case .dining: "Dining"; case .courses: "Courses"; case .grades: "Grades"
    case .plans: "Degree Plan"; case .poBox: "PO Box"; case .wifi: "Wi-Fi"; case .account: "Account"; case .jobs: "Jobs"; case .more: "More"
    }
  }
  var icon: String {
    switch self {
    case .today: "sun.max"; case .schedule: "calendar"; case .hours: "clock"; case .dining: "fork.knife"; case .courses: "books.vertical"; case .grades: "checkmark.seal"
    case .plans: "list.bullet.clipboard"; case .poBox: "envelope"; case .wifi: "wifi"; case .account: "dollarsign.circle"; case .jobs: "briefcase"; case .more: "ellipsis"
    }
  }
  /// The same screen, for when it isn't in the tab bar.
  var route: Route? {
    switch self {
    case .today, .more: nil
    case .schedule: .schedule; case .hours: .hours; case .dining: .dining; case .courses: .courses; case .grades: .grades
    case .plans: .plans; case .poBox: .postOffice; case .wifi: .wifi; case .account: .account; case .jobs: .jobs
    }
  }
}

/// Lets a screen switch tabs or open the "Log hours" sheet from anywhere.
@Observable final class Navigator {
  var tab: AppTab = .today
  var isLoggingHours = false
  /// Set while the Log Hours sheet is adding a timed shift.
  var isLoggingShift = false
  var morePath: [Route] = []
  /// The PO box screen should ask for Face ID and then show the combination.
  var revealsCombination = false

  /// Tabs that suit this student, until they pick their own.
  var automatic: [AppTab] = [.schedule, .hours, .courses]
  private(set) var picked = UserDefaults.standard.string(forKey: "tabs").map { $0.split(separator: ",").compactMap { AppTab(rawValue: String($0)) }.filter(AppTab.choices.contains) }
  /// The tabs between Today and More.
  var chosen: [AppTab] { Array((picked ?? automatic).prefix(AppTab.room)) }

  /// Nil goes back to the automatic ones.
  func pick(_ tabs: [AppTab]?) {
    picked = tabs
    UserDefaults.standard.set(tabs?.map(\.rawValue).joined(separator: ","), forKey: "tabs")
  }

  /// Switches to a tab, or opens its screen under More when it isn't in the tab bar.
  func show(_ tab: AppTab) {
    if let route = tab.route, !chosen.contains(tab) { self.tab = .more; morePath = [route] } else { self.tab = tab }
  }

  func open(_ destination: Destination) {
    isLoggingHours = false; isLoggingShift = false
    switch destination {
    case .today: tab = .today
    case .schedule: show(.schedule)
    case .hours: show(.hours)
    case .logHours: show(.hours); isLoggingHours = true
    case .shift:
      tab = .today
      if ShiftClock.shared.current?.end != nil { isLoggingShift = true }
    case .poBox: revealsCombination = true; show(.poBox)
    case .dining: show(.dining)
    case .grades: show(.grades)
    }
  }
}

extension View {
  /// Put this on the root of each tab's NavigationStack.
  func infoDestinations() -> some View {
    navigationDestination(for: Route.self) { RouteView(route: $0) }
  }
}

struct RouteView: View {
  let route: Route
  var body: some View {
      switch route {
      case .schedule: ScheduleView()
      case .hours: WorkStudyView()
      case .finals: FinalsView()
      case .tabs: TabsView()
      case .postOffice: PostOfficeView()
      case .wifi: WiFiView()
      case .housing: HousingView()
      case .profile: ProfileView()
      case .grades: GradesView()
      case .transcript: TranscriptView()
      case .plans: DegreePlansView()
      case .plan(let plan): DegreePlanView(summary: plan)
      case .academics: AcademicsView()
      case .substitutions: SubstitutionsView()
      case .account: AccountView()
      case .preBill: PreBillView()
      case .jobs: JobsView()
      case .workStudySummary: WorkStudySummaryView()
      case .course(let offering): CourseDetailView(offering: offering)
      case .scheduledCourse(let course, let semester): ScheduledCourseView(course: course, semester: semester)
      case .allPages: AllPagesView()
      case .settings: SettingsView()
      case .dining: DiningView()
      case .courses: CoursesView()
      case .web(let title, let path): PortalWebView(title: title, path: path)
      }
  }
}
