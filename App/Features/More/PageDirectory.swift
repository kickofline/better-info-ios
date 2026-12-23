import InfoKit
import SwiftUI

/// Where a row leads: a screen pushed on this tab, or another tab.
enum PageDestination: Hashable { case route(Route), tab(AppTab) }

/// A readable name and description for an INFO page, and the app screen that replaces it, if any.
struct PageInfo {
  var title, summary: String
  var sendsForms: Bool
  var native: PageDestination?

  init(_ title: String, _ summary: String, sendsForms: Bool = false, native: PageDestination? = nil) {
    self.title = title; self.summary = summary; self.sendsForms = sendsForms; self.native = native
  }

  static func find(_ path: String) -> PageInfo? {
    let file = fileName(path)
    guard file == "swipesurv.php" else { return known[file] }
    return isEntranceSurvey(path)
      ? .init("Arts series entrance survey", "Complete your Arts Engagement entrance survey.", sendsForms: true)
      : .init("Arts series survey responses", "Your submitted Arts Engagement event responses.")
  }

  /// The same page can be listed under two groups with different query strings. This key treats them as one.
  static func key(_ path: String) -> String {
    let file = fileName(path)
    if file == "swipesurv.php" { return isEntranceSurvey(path) ? file + "?in" : file }
    return known[file] == nil ? path.lowercased() : file
  }

  private static func fileName(_ path: String) -> String {
    (path.split(separator: "?", maxSplits: 1).first?.split(separator: "/").last).map { $0.lowercased() } ?? ""
  }

  private static func isEntranceSurvey(_ path: String) -> Bool { path.lowercased().contains("svtype=in") }

  private static let known: [String: PageInfo] = [
    "billboard.php": .init("Campus billboard", "Student and campus posts on Ouachita INFO."),
    "billboard1.php": .init("My billboard entries", "Create or edit your campus billboard posts.", sendsForms: true),
    "prepregister.php": .init("Online check-in", "Complete semester check-in steps before classes begin.", sendsForms: true),
    "photoapt.php": .init("Yearbook photo appointments", "Pick or check your Ouachitonian portrait time slot.", sendsForms: true),
    "sindrc.php": .init("Directory and menu preferences", "Choose what appears in the campus directory and portal menu.", sendsForms: true),
    "stu_oens.php": .init("OENS text alerts", "Manage your emergency text message number for campus alerts.", sendsForms: true),
    "stchgpw.php": .init("Change INFO password", "Update the password you use to sign in to Ouachita INFO.", sendsForms: true),
    "stsetpas.php": .init("Tigermail and Canvas account", "Create or update your Office 365 and Canvas credentials.", sendsForms: true),
    "parpass.php": .init("Parent portal settings", "Control parent access and credentials for Ouachita INFO.", sendsForms: true),
    "w_stuaddr.php": .init("Change student address", "Update your mailing or permanent address with the Registrar.", sendsForms: true),
    "academic_change.php": .init("Academic change form", "Request a change to your major, minor, emphasis, or advisor.", sendsForms: true),
    "dropaddr.php": .init("Drop, add, or withdrawal request", "Submit a schedule change request for the current registration term.", sendsForms: true),
    "gradeappeal.php": .init("Grade appeal", "Submit a formal grade appeal request.", sendsForms: true),
    "clssub.php": .init("Course substitution form", "Request approval to substitute a course toward a degree requirement.", sendsForms: true),
    "reqsemvar.php": .init("Enrollment verification letter", "Request an official enrollment verification letter from the Registrar.", sendsForms: true),
    "requestimm.php": .init("Request immunization records", "Have your immunization records sent out from campus health services.", sendsForms: true),
    "reqsogs.php": .init("Statement of good standing", "Request an official statement of good standing letter.", sendsForms: true),
    "saappl.php": .init("Study abroad application", "Apply for an OBU study abroad term through the Grant Center.", sendsForms: true),
    "traccess.php": .init("Transcript request", "Order an official Ouachita transcript.", sendsForms: true),
    "gradclassr.php": .init("Undergrad request for grad class", "Request permission to enroll in a graduate-level course.", sendsForms: true),
    "w_fil1098t.php": .init("1098-T tax form", "View and print your IRS Form 1098-T tuition statement."),
    "awardletter.php": .init("Accept or decline loans", "Review and respond to offered student loans for the academic year.", sendsForms: true),
    "stu_mbsvch.php": .init("Bookstore textbook information", "Textbook voucher and BBA/OBU bookstore details for your classes."),
    "finaidoffer.php": .init("Financial aid offer letter", "Itemized scholarships, grants, work study, and loan offers."),
    "workstudypacket.php": .init("Work study student packet", "Required campus employment documents and onboarding forms.", sendsForms: true),
    "hsintent1.php": .init("Housing: Fall application", "Submit your residence hall preferences for the Fall semester.", sendsForms: true),
    "houscontracts.php": .init("Housing contract", "Review or sign your campus housing contract.", sendsForms: true),
    "hsintent.php": .init("Housing: Spring intentions", "Confirm your Spring semester residence hall plans.", sendsForms: true),
    "loftrental.php": .init("Loft rental agreement", "Review or request a residence hall bed loft rental.", sendsForms: true),
    "hous2checkin.php": .init("Housing check-in and check-out", "Room condition inspection and semester check-in console.", sendsForms: true),
    "applinfo.php": .init("Application information", "Admissions application details on file with OBU."),
    "grdchkapt.php": .init("Grad check appointment", "Schedule your degree audit appointment with the Registrar.", sendsForms: true),
    "rsvpsys.php": .init("OBU room reservations", "Reserve campus rooms and check existing bookings.", sendsForms: true),
    "walker.php": .init("Reserve Walker Conference Center", "Public access room reservation schedule for Walker.", sendsForms: true),
    "endowthankstu.php": .init("Scholarship thank you notes", "Write and submit thank you notes for endowed scholarships.", sendsForms: true),
    "sestuvote.php": .init("Student elections", "Vote in active Ouachita Student Senate elections.", sendsForms: true),
    "soundboard.php": .init("Student Senate soundboard", "Send feedback or proposals to Student Senate.", sendsForms: true),
    "tcamaster.php": .init("Traffic court appeal", "Appeal a campus parking citation through Student Senate traffic court.", sendsForms: true),
    "saclssub.php": .init("Study abroad course substitutions", "Approved course equivalencies and substitution guidance for study abroad."),
    "polls.php": .init("OBU surveys", "Active campus surveys and feedback forms.", sendsForms: true),
    "contact.php": .init("Contact campus office", "Send a message to an Ouachita campus office.", sendsForms: true),
    "stusched.php": .init("Class schedule", "Your classes, times and rooms.", native: .tab(.schedule)),
    "classsched.php": .init("Course listing", "Find classes and open seats.", native: .tab(.courses)),
    "ws_stuhours.php": .init("Work-study hours", "Log and track your hours.", native: .tab(.hours)),
    "ws_stuhrssummary.php": .init("Work-study summary", "Hours and pay so far.", native: .route(.workStudySummary)),
    "uspsbox.php": .init("PO box", "Box number and combination.", native: .route(.postOffice)),
    "stuservinfo.php": .init("Housing and chapel", "Your room, chapel seat and chapel credits.", native: .route(.housing)),
    "stuprofile.php": .init("My profile", "Contact details OBU has on file.", native: .route(.profile)),
    "grades.php": .init("Grades", "Midterm and final grades.", native: .route(.grades)),
    "sttrans.php": .init("Transcript", "Unofficial transcript and GPA.", native: .route(.transcript)),
    "dplist.php": .init("Degree plan", "Requirements finished and still to go.", native: .route(.plans)),
    "genacademic.php": .init("Arts engagement", "Arts events, classification and degrees.", native: .route(.academics)),
    "subsheet.php": .init("Course substitutions", "Substitutions approved for your degree.", native: .route(.substitutions)),
    "fininfo.php": .init("Account balance", "Balance, deposit and statements.", native: .route(.account)),
    "regbill.php": .init("Pre-bill", "Expected charges and aid for next semester.", native: .route(.preBill)),
    "jobboard.php": .init("Job board", "Campus and outside jobs.", native: .route(.jobs)),
    "landingpage.php": .init("INFO dashboard", "Announcements and notices from OBU."),
    "p3calendar.php": .init("Semester calendar", "Dates and deadlines for the semester."),
  ]
}

/// One page from INFO's menu, ready to show.
struct DirectoryPage: Identifiable {
  let id, key, title, summary, group, originalTitle: String
  let destination: PageDestination
  var isNative: Bool

  init(_ item: MenuItem) {
    let info = PageInfo.find(item.href)
    id = item.id
    key = PageInfo.key(item.href)
    title = info?.title ?? item.title
    summary = info?.summary ?? ""
    group = item.group
    originalTitle = item.title
    isNative = info?.native != nil
    destination = info?.native ?? .route(.web(title: title, path: item.href))
  }

  func matches(_ query: String) -> Bool { searchMatches(query, in: [title, summary, originalTitle, group]) }
}

/// Every word typed has to appear somewhere, in any order.
func searchMatches(_ query: String, in fields: [String]) -> Bool {
  let text = fields.joined(separator: " ")
  return query.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedStandardContains($0) }
}

/// Opens a page: pushes a screen, or switches to the tab that already has it.
struct DestinationRow<Content: View>: View {
  let destination: PageDestination
  @ViewBuilder let label: Content
  @Environment(Navigator.self) private var navigator

  var body: some View {
    switch destination {
    case .route(let route): NavigationLink(value: route) { label }
    case .tab(let tab): Button { navigator.show(tab) } label: { label.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }.buttonStyle(.plain)
    }
  }
}

struct PageRow: View {
  let page: DirectoryPage
  var body: some View {
    DestinationRow(destination: page.destination) {
      VStack(alignment: .leading, spacing: 2) {
        Text(page.title)
        if !page.summary.isEmpty { Text(page.summary).font(.subheadline).foregroundStyle(.secondary) }
      }
    }
  }
}
