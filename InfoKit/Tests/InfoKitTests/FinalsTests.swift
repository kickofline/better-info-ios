import Foundation
import Testing
@testable import InfoKit

private func course(_ slot: String, _ days: String = "", _ time: String = "") -> ScheduledCourse {
  .init(seq: "", dept: "MATH", number: "1103", title: "", timeSlot: slot, room: "", instructor: "", meeting: Meeting(days, time), credits: 3)
}

@Test func finalsFollowTheTimeSlot() throws {
  let html = try String(contentsOf: #require(Bundle.module.url(forResource: "STUSCHED.php", withExtension: "html", subdirectory: "Fixtures")), encoding: .utf8)
  let terms = try InfoParser.schedule(html)
  #expect(ExamSchedule.covering(terms[0]) == nil)  // OBU's fall sheet isn't in the app
  let spring = try #require(ExamSchedule.covering(terms[1]))
  func text(_ number: String) -> String? {
    terms[1].courses.first { $0.number == number }.flatMap(spring.exam).map { "\($0.day.month)/\($0.day.day) \($0.start / 60):\(String(format: "%02d", $0.start % 60))-\($0.end / 60):\(String(format: "%02d", $0.end % 60))" }
  }
  // Copied from OBU's Spring 2027 sheet.
  #expect(text("2233") == "5/7 8:00-9:40")     // TTh 11:00, F
  #expect(text("1023") == "5/6 8:00-9:40")     // TTh 8:30, B
  #expect(text("2113") == "5/5 11:00-12:40")   // MWF 1:00, J
  #expect(text("2054") == "5/3 8:00-9:40")     // MWF 9:00, C
  #expect(text("2051") == "5/5 14:00-15:40")   // K
  #expect(text("2030") == nil)                 // a lab, LN
  #expect(text("1000") == nil)                 // chapel, D
}

@Test func everySlotOnTheSheet() {
  let sheet = ExamSchedule.all[0]
  let days = ["C": 3, "G": 4, "A": 5, "B": 6, "F": 7, "O": 3, "L": 4, "J": 5, "H": 6, "N": 7, "I": 3, "M": 4, "K": 5, "E": 6, "X": 3, "Y": 4]
  for (slot, day) in days { #expect(sheet.exam(for: course(slot))?.day.day == day) }
  #expect(sheet.exam(for: course("X"))?.start == 1080)
  // Without a letter, the meeting time has to match a slot exactly.
  #expect(sheet.exam(for: course("", "MWF", "10:00-10:50")) == sheet.exam(for: course("E")))
  #expect(sheet.exam(for: course("", "TTH", "02:00-03:15")) == sheet.exam(for: course("K")))
  #expect(sheet.exam(for: course("", "TTH", "10:00-10:50")) == nil)
  #expect(sheet.exam(for: course("", "W", "01:00-02:50")) == nil)
}

@Test func calendarFileHasFinals() throws {
  var term = SemesterSchedule(semester: "Spring 2027", termLabel: "", dateRangeText: "", startDate: .init(year: 2027, month: 1, day: 12), endDate: .init(year: 2027, month: 5, day: 7), totalHours: 3, courses: [course("C", "MWF", "09:00-09:50")])
  term.courses[0].title = "Calculus"
  let ics = ScheduleLogic.ics(for: term)
  #expect(ics.contains("UNTIL=20270503T045959Z"))
  #expect(ics.contains("DTSTART;TZID=America/Chicago:20270503T080000"))
  #expect(ics.contains("SUMMARY:Final: Calculus"))
}

@Test func whenGradesPost() {
  func row(_ final: String) -> GradeRow { .init(seq: "1", dept: "MATH", number: "1103", title: "", midterm: "", final: final, instructor: "", credits: 3) }
  let notice = "Final Grades for Fall Semester will be available on 12/22/2026 at 12:00 p.m."
  func page(_ finals: String...) -> GradesPage { .init(notice: notice, semester: "Fall 2026", rows: finals.map(row)) }
  let due = CalendarDay(year: 2026, month: 12, day: 23)
  #expect(GradeLogic.isPosting(page("A", ""), schedules: [], on: due))
  #expect(!GradeLogic.isPosting(page("A", "B"), schedules: [], on: due))
  #expect(!GradeLogic.isPosting(page("", ""), schedules: [], on: .init(year: 2026, month: 10, day: 1)))
  #expect(!GradeLogic.isPosting(nil, schedules: [], on: due))
  #expect(GradeLogic.posted(page("A", "", "N/A")).count == 1)
}

@Test func fullTitles() async {
  #expect(await Catalog.fullTitle("CSCI 3103", info: "VIDEO GAME DEVT") == "Video Game Development")
  #expect(await Catalog.fullTitle("CHAP 1000", info: "CHAPEL") == "Chapel")
  #expect(await Catalog.fullTitle("CSCI 4083", info: "CLOUD SYSTEMS") == "CLOUD SYSTEMS")
  #expect(await Catalog.fullTitle("PHYS 2030", info: "GEN PHYS LAB I") == "GEN PHYS LAB I")
}

// MARK: INFO changes a page

private func source(_ name: String) throws -> String {
  try String(contentsOf: #require(Bundle.module.url(forResource: name, withExtension: "php.html", subdirectory: "Fixtures")), encoding: .utf8)
}

@Test func changedPagesFailInsteadOfLookingEmpty() throws {
  /// The page with its table columns moved two to the left.
  func moved(_ name: String) throws -> String {
    try source(name).replacing(#/(<tr[^>]*>)\s*<td\b[\s\S]*?</td>\s*<td\b[\s\S]*?</td>/#) { $0.1 }
  }
  #expect(throws: ParseError.self) { try InfoParser.schedule(moved("STUSCHED")) }
  #expect(throws: ParseError.self) { try InfoParser.grades(moved("GRADES")) }
  #expect(throws: ParseError.self) { try InfoParser.workStudy(moved("WS_STUHOURS")) }
  // Never a made-up zero balance.
  #expect(throws: ParseError.unreadable("Account balance")) { try InfoParser.account(source("FININFO").replacing("Current Account Balance", with: "Balance Today")) }
  #expect(throws: ParseError.unreadable("PO box combination")) { try InfoParser.postOfficeBox(source("USPSBOX").replacing(#/stop(\s|<[^>]*>)+at(\s|<[^>]*>)+20/#, with: "go to 20")) }
}

@Test func layoutsHoldNothingPrivate() throws {
  let layout = InfoParser.layout(of: try source("STUSCHED"))
  #expect(layout.contains("listtable"))
  #expect(layout.contains("Time Slot"))
  for word in ["Jordan", "Alex", "99001", "LITERAT", "JSC", "Smith"] { #expect(!layout.contains(word)) }
  #expect(!InfoParser.layout(of: try source("USPSBOX")).contains("20"))
  print(layout)
}
