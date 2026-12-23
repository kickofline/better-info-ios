import Foundation

// Shared contract. Names and types here are used by the app and the parsers; do not rename.

public enum DayCode: String, Codable, Sendable, CaseIterable, Hashable {
  case mon = "M", tue = "T", wed = "W", thu = "R", fri = "F"
  /// Calendar weekday number (Sunday = 1).
  public var weekday: Int { switch self { case .mon: 2; case .tue: 3; case .wed: 4; case .thu: 5; case .fri: 6 } }
  public var shortName: String { switch self { case .mon: "Mon"; case .tue: "Tue"; case .wed: "Wed"; case .thu: "Thu"; case .fri: "Fri" } }
}

/// Meeting pattern shared by scheduled courses and course listings.
public struct Meeting: Codable, Sendable, Hashable {
  public var daysText: String      // raw, e.g. "MWF", "TTH", "TBA"
  public var timeText: String      // raw, e.g. "10:00-10:50"
  public var days: [DayCode]
  public var startMinute: Int?     // minutes after midnight, nil when TBA
  public var endMinute: Int?
  public init(daysText: String, timeText: String, days: [DayCode], startMinute: Int?, endMinute: Int?) {
    self.daysText = daysText; self.timeText = timeText; self.days = days
    self.startMinute = startMinute; self.endMinute = endMinute
  }
}

public struct ScheduledCourse: Codable, Sendable, Hashable, Identifiable {
  public var id: String { "\(seq)|\(code)|\(meeting.daysText)|\(meeting.timeText)" }
  public var seq, dept, number, title, timeSlot, room, instructor: String
  public var meeting: Meeting
  public var credits: Double
  public var code: String { "\(dept) \(number)" }
  public init(seq: String, dept: String, number: String, title: String, timeSlot: String, room: String, instructor: String, meeting: Meeting, credits: Double) {
    self.seq = seq; self.dept = dept; self.number = number; self.title = title; self.timeSlot = timeSlot
    self.room = room; self.instructor = instructor; self.meeting = meeting; self.credits = credits
  }
}

public struct SemesterSchedule: Codable, Sendable, Hashable, Identifiable {
  public var id: String { semester + "|" + termLabel }
  public var semester: String      // "Fall 2026"
  public var termLabel: String
  public var dateRangeText: String
  public var startDate: CalendarDay?
  public var endDate: CalendarDay?
  public var totalHours: Double
  public var courses: [ScheduledCourse]
  public init(semester: String, termLabel: String, dateRangeText: String, startDate: CalendarDay?, endDate: CalendarDay?, totalHours: Double, courses: [ScheduledCourse]) {
    self.semester = semester; self.termLabel = termLabel; self.dateRangeText = dateRangeText
    self.startDate = startDate; self.endDate = endDate; self.totalHours = totalHours; self.courses = courses
  }
}

/// A date without time or zone. OBU writes MM/DD/YYYY.
public struct CalendarDay: Codable, Sendable, Hashable, Comparable {
  public var year, month, day: Int
  public init(year: Int, month: Int, day: Int) { self.year = year; self.month = month; self.day = day }
  public static func < (a: Self, b: Self) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }
}

// MARK: Work study

public struct WorkStudyAction: Codable, Sendable, Hashable {
  public var label: String         // "Edit", "Delete", ...
  public var href: String
  public init(label: String, href: String) { self.label = label; self.href = href }
}

public struct WorkStudyEntry: Codable, Sendable, Hashable, Identifiable {
  public enum Status: String, Codable, Sendable { case needsSignoff, awaitingSupervisor, awaitingPayroll, paid }
  public var id: String { "\(dateText)|\(hours)|\(index)" }
  public var index: Int            // position in the list, keeps ids unique
  public var dateText: String
  public var date: CalendarDay?
  public var hours: Double
  public var studentSignoff, supervisorSignoff, dateProcessed: String
  public var locked: Bool
  public var actions: [WorkStudyAction]
  public var status: Status {
    if !dateProcessed.isEmpty { return .paid }
    if !supervisorSignoff.isEmpty { return .awaitingPayroll }
    return studentSignoff.isEmpty ? .needsSignoff : .awaitingSupervisor
  }
  public init(index: Int, dateText: String, date: CalendarDay?, hours: Double, studentSignoff: String, supervisorSignoff: String, dateProcessed: String, locked: Bool, actions: [WorkStudyAction]) {
    self.index = index; self.dateText = dateText; self.date = date; self.hours = hours
    self.studentSignoff = studentSignoff; self.supervisorSignoff = supervisorSignoff
    self.dateProcessed = dateProcessed; self.locked = locked; self.actions = actions
  }
}

public struct FormField: Codable, Sendable, Hashable {
  public var name, value: String
  public init(name: String, value: String) { self.name = name; self.value = value }
}

/// OBU's own add/change/delete form, exactly as served. Hidden fields are echoed back untouched.
public struct WorkStudyForm: Codable, Sendable, Hashable {
  public var action: String        // "WS_StuHours.php"
  public var mode: String          // submit button value: "Add", "Change", "Delete"
  public var dateText: String
  public var hoursText: String
  public var hiddenFields: [FormField]
  public init(action: String, mode: String, dateText: String, hoursText: String, hiddenFields: [FormField]) {
    self.action = action; self.mode = mode; self.dateText = dateText; self.hoursText = hoursText; self.hiddenFields = hiddenFields
  }
}

public struct WorkStudyTotals: Codable, Sendable, Hashable {
  public var supervisor = "", department = ""
  public var hoursPaid = 0.0, amountPaid = 0.0, unpaidHours = 0.0
  public var availableHours = 0.0, availableAmount = 0.0, hoursLeft = 0.0
  /// amountPaid/hoursPaid, else availableAmount/availableHours, rounded to cents.
  public var hourlyRate: Double?
  public init() {}
}

public struct WorkStudyPage: Codable, Sendable, Hashable {
  public var totals: WorkStudyTotals
  public var entries: [WorkStudyEntry]
  public var form: WorkStudyForm?
  public var previousPage: Int?
  public var nextPage: Int?
  /// Any validation or error text OBU printed on the page, else nil.
  public var message: String?
  public init(totals: WorkStudyTotals, entries: [WorkStudyEntry], form: WorkStudyForm?, previousPage: Int?, nextPage: Int?, message: String?) {
    self.totals = totals; self.entries = entries; self.form = form
    self.previousPage = previousPage; self.nextPage = nextPage; self.message = message
  }
}

public struct WorkStudySummary: Codable, Sendable, Hashable {
  public struct Row: Codable, Sendable, Hashable { public var label: String; public var hours: Double
    public init(label: String, hours: Double) { self.label = label; self.hours = hours } }
  public var totals: WorkStudyTotals
  public var rows: [Row]
  public init(totals: WorkStudyTotals, rows: [Row]) { self.totals = totals; self.rows = rows }
}

// MARK: Course listing

public struct CourseOffering: Codable, Sendable, Hashable, Identifiable {
  public var id: String { "\(seq)|\(code)|\(term)" }
  public var seq, dept, number, title: String
  public var maxSeats, enrolled, petitions: Int
  public var isFull: Bool
  public var timeSlot, term, room, instructor, school, departmentName: String
  public var meeting: Meeting
  public var notes: [String]
  public var credits: Double
  public var code: String { "\(dept) \(number)" }
  public var openSeats: Int { max(0, maxSeats - enrolled) }
  public init(seq: String, dept: String, number: String, title: String, maxSeats: Int, enrolled: Int, petitions: Int, isFull: Bool, timeSlot: String, term: String, room: String, instructor: String, school: String, departmentName: String, meeting: Meeting, notes: [String], credits: Double) {
    self.seq = seq; self.dept = dept; self.number = number; self.title = title; self.maxSeats = maxSeats
    self.enrolled = enrolled; self.petitions = petitions; self.isFull = isFull; self.timeSlot = timeSlot
    self.term = term; self.room = room; self.instructor = instructor; self.school = school
    self.departmentName = departmentName; self.meeting = meeting; self.notes = notes; self.credits = credits
  }
}

public struct SelectOption: Codable, Sendable, Hashable, Identifiable {
  public var id: String { value }
  public var value, label: String
  public var selected: Bool
  public init(value: String, label: String, selected: Bool) { self.value = value; self.label = label; self.selected = selected }
}

public struct CourseListingPage: Codable, Sendable, Hashable {
  public var semesters: [SelectOption]      // SEM_filt
  public var programs: [SelectOption]       // MLLOC_filt
  public var currentPage, totalPages: Int
  public var offerings: [CourseOffering]
  /// Every named control of the filter form with its current value, for a search request.
  public var filterFields: [FormField]
  public init(semesters: [SelectOption], programs: [SelectOption], currentPage: Int, totalPages: Int, offerings: [CourseOffering], filterFields: [FormField]) {
    self.semesters = semesters; self.programs = programs; self.currentPage = currentPage
    self.totalPages = totalPages; self.offerings = offerings; self.filterFields = filterFields
  }
}

// MARK: Records

public struct GradeRow: Codable, Sendable, Hashable, Identifiable {
  public var id: String { seq + "|" + code }
  public var seq, dept, number, title, midterm, final, instructor: String
  public var credits: Double
  public var code: String { "\(dept) \(number)" }
  public init(seq: String, dept: String, number: String, title: String, midterm: String, final: String, instructor: String, credits: Double) {
    self.seq = seq; self.dept = dept; self.number = number; self.title = title
    self.midterm = midterm; self.final = final; self.instructor = instructor; self.credits = credits
  }
}
public struct GradesPage: Codable, Sendable, Hashable {
  public var notice, semester: String
  public var rows: [GradeRow]
  public init(notice: String, semester: String, rows: [GradeRow]) { self.notice = notice; self.semester = semester; self.rows = rows }
}

public struct TranscriptCourse: Codable, Sendable, Hashable {
  public var isTransfer: Bool
  public var dept, number, title, grade: String
  public var attempted, earned, qualityPoints: Double
  public var code: String { "\(dept) \(number)" }
  public init(isTransfer: Bool, dept: String, number: String, title: String, grade: String, attempted: Double, earned: Double, qualityPoints: Double) {
    self.isTransfer = isTransfer; self.dept = dept; self.number = number; self.title = title; self.grade = grade
    self.attempted = attempted; self.earned = earned; self.qualityPoints = qualityPoints
  }
}
public struct TranscriptTotals: Codable, Sendable, Hashable {
  public var attempted = 0.0, earned = 0.0, qualityPoints = 0.0, gpa = 0.0
  public init() {}
}
public struct TranscriptTerm: Codable, Sendable, Hashable, Identifiable {
  public var id: String { semester + "|" + institution }
  public var semester, institution, note: String
  public var courses: [TranscriptCourse]
  public var semesterTotals, obuTotals, cumulativeTotals: TranscriptTotals
  public var chapelCredits: Double
  public init(semester: String, institution: String, note: String, courses: [TranscriptCourse], semesterTotals: TranscriptTotals, obuTotals: TranscriptTotals, cumulativeTotals: TranscriptTotals, chapelCredits: Double) {
    self.semester = semester; self.institution = institution; self.note = note; self.courses = courses
    self.semesterTotals = semesterTotals; self.obuTotals = obuTotals; self.cumulativeTotals = cumulativeTotals; self.chapelCredits = chapelCredits
  }
}

public struct AcademicStatus: Codable, Sendable, Hashable {
  public struct ArtsYear: Codable, Sendable, Hashable { public var year, music, art, theater, survey: String
    public init(year: String, music: String, art: String, theater: String, survey: String) { self.year = year; self.music = music; self.art = art; self.theater = theater; self.survey = survey } }
  public struct Honors: Codable, Sendable, Hashable { public var semester, summary: String
    public init(semester: String, summary: String) { self.semester = semester; self.summary = summary } }
  public var classification = "", firstDegree = "", secondDegree = ""
  public var artsAttended = 0, artsRequired = 0
  public var artsYears: [ArtsYear] = []
  public var honors: [Honors] = []
  public init() {}
}

public struct Substitution: Codable, Sendable, Hashable {
  public var category, dept, number, title, info: String
  public init(category: String, dept: String, number: String, title: String, info: String) { self.category = category; self.dept = dept; self.number = number; self.title = title; self.info = info }
}

public struct DegreePlanSummary: Codable, Sendable, Hashable, Identifiable {
  public var id: String            // SMTRCK
  public var degree, type, created, declared, major, catalogYear, plannedGraduation, createdBy: String
  public init(id: String, degree: String, type: String, created: String, declared: String, major: String, catalogYear: String, plannedGraduation: String, createdBy: String) {
    self.id = id; self.degree = degree; self.type = type; self.created = created; self.declared = declared
    self.major = major; self.catalogYear = catalogYear; self.plannedGraduation = plannedGraduation; self.createdBy = createdBy
  }
}
public struct DegreePlanCourse: Codable, Sendable, Hashable, Identifiable {
  public enum Status: String, Codable, Sendable, CaseIterable { case completed, transfer, inProgress, planned, notRequired, unplaced }
  public var id, section, dept, number, title, grade, term, level: String
  public var hours: Double
  public var status: Status
  public var notes: [String]
  public var transferSource: String?
  public var code: String { dept.isEmpty ? title : "\(dept) \(number)" }
  public init(id: String, section: String, dept: String, number: String, title: String, grade: String, term: String, level: String, hours: Double, status: Status, notes: [String], transferSource: String?) {
    self.id = id; self.section = section; self.dept = dept; self.number = number; self.title = title; self.grade = grade
    self.term = term; self.level = level; self.hours = hours; self.status = status; self.notes = notes; self.transferSource = transferSource
  }
}
public struct DegreePlan: Codable, Sendable, Hashable, Identifiable {
  public var id: String
  public var degree, major, minor, catalogYear, advisor, plannedGraduation, dateDeclared: String
  public var sections: [String]
  public var courses: [DegreePlanCourse]
  public init(id: String, degree: String, major: String, minor: String, catalogYear: String, advisor: String, plannedGraduation: String, dateDeclared: String, sections: [String], courses: [DegreePlanCourse]) {
    self.id = id; self.degree = degree; self.major = major; self.minor = minor; self.catalogYear = catalogYear
    self.advisor = advisor; self.plannedGraduation = plannedGraduation; self.dateDeclared = dateDeclared; self.sections = sections; self.courses = courses
  }
}

// MARK: Campus, profile, money, jobs, menu

public struct Housing: Codable, Sendable, Hashable {
  public var residenceHall = "", room = "", roommate = "", chapelSeat = ""
  public var chapelAbsences = 0, chapelCredits = 0
  public var chapelAsOf = ""
  public init() {}
}
public struct PostOfficeBox: Codable, Sendable, Hashable {
  public var number = ""
  public var combination: [String] = []   // the three stops, in order
  public var steps: [String] = []         // OBU's numbered instructions, one per line, numbering removed
  public init() {}
}
public struct WiFiInfo: Codable, Sendable, Hashable {
  public var name = "", passphrase = ""
  public init() {}
}
public struct LabeledValue: Codable, Sendable, Hashable {
  public var label, value: String
  public init(label: String, value: String) { self.label = label; self.value = value }
}
public struct Contact: Codable, Sendable, Hashable {
  public var role = "", relation = "", name = "", address = "", phone = "", email = ""
  public var extra: [LabeledValue] = []
  public init() {}
}
public struct StudentProfile: Codable, Sendable, Hashable {
  public var fullName = "", preferredName = "", campusPhone = "", obuBox = "", mailingAddress = "", email = "", residence = ""
  public var extra: [LabeledValue] = []
  public var contacts: [Contact] = []
  public var wifi = WiFiInfo()
  public init() {}
}
public struct AccountStatement: Codable, Sendable, Hashable {
  public var dateText: String
  public var previousBalance, charges, credits, newBalance, paymentDue: Decimal
  public init(dateText: String, previousBalance: Decimal, charges: Decimal, credits: Decimal, newBalance: Decimal, paymentDue: Decimal) {
    self.dateText = dateText; self.previousBalance = previousBalance; self.charges = charges; self.credits = credits; self.newBalance = newBalance; self.paymentDue = paymentDue
  }
}
public struct AccountSummary: Codable, Sendable, Hashable {
  public var currentBalance: Decimal; public var housingDeposit: Decimal; public var statements: [AccountStatement]
  public init(currentBalance: Decimal, housingDeposit: Decimal, statements: [AccountStatement]) { self.currentBalance = currentBalance; self.housingDeposit = housingDeposit; self.statements = statements }
}
public struct PreBill: Codable, Sendable, Hashable {
  public struct Line: Codable, Sendable, Hashable { public var code, description: String; public var amount: Decimal; public var isAid: Bool
    public init(code: String, description: String, amount: Decimal, isAid: Bool) { self.code = code; self.description = description; self.amount = amount; self.isAid = isAid } }
  public var title, dueLabel: String
  public var balanceDue, totalCharges, totalAid: Decimal
  public var lines: [Line]
  public init(title: String, dueLabel: String, balanceDue: Decimal, totalCharges: Decimal, totalAid: Decimal, lines: [Line]) { self.title = title; self.dueLabel = dueLabel; self.balanceDue = balanceDue; self.totalCharges = totalCharges; self.totalAid = totalAid; self.lines = lines }
}
public struct JobPosting: Codable, Sendable, Hashable, Identifiable {
  public var id, endDate, title, employer, jobType, preferredClass, website, contactName, contactEmail: String
  public init(id: String, endDate: String, title: String, employer: String, jobType: String, preferredClass: String, website: String, contactName: String, contactEmail: String) {
    self.id = id; self.endDate = endDate; self.title = title; self.employer = employer; self.jobType = jobType
    self.preferredClass = preferredClass; self.website = website; self.contactName = contactName; self.contactEmail = contactEmail
  }
}
public struct MenuItem: Codable, Sendable, Hashable, Identifiable {
  public var id: String { group + "|" + title + "|" + href }
  public var title, href, group: String   // href is site-relative, e.g. "/info/p3/POLLS.php?P3PROG=POLLS"
  public init(title: String, href: String, group: String) { self.title = title; self.href = href; self.group = group }
}
public struct PortalMenu: Codable, Sendable, Hashable {
  public var studentName: String; public var items: [MenuItem]
  public init(studentName: String, items: [MenuItem]) { self.studentName = studentName; self.items = items }
}
