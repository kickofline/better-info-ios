import InfoKit
import SwiftUI

/// Every pushable screen. Any feature can link to another with `NavigationLink(value: Route.wifi)`.
enum Route: Hashable {
  case postOffice, wifi, housing, profile
  case grades, transcript, plans, plan(DegreePlanSummary), academics, substitutions
  case account, preBill, jobs
  case workStudySummary
  case course(CourseOffering), scheduledCourse(ScheduledCourse, semester: String)
  case allPages, settings
  case web(title: String, path: String)
}

enum AppTab: Hashable { case today, schedule, hours, courses, more }

/// Lets a screen switch tabs or open the "Log hours" sheet from anywhere.
@Observable final class Navigator {
  var tab: AppTab = .today
  var isLoggingHours = false
}

extension View {
  /// Put this on the root of each tab's NavigationStack.
  func infoDestinations() -> some View {
    navigationDestination(for: Route.self) { route in
      switch route {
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
      case .web(let title, let path): PortalWebView(title: title, path: path)
      }
    }
  }
}
