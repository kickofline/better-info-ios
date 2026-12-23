import Foundation
import Testing
@testable import InfoKit

func fixture(_ name: String) throws -> String {
  let url = try #require(Bundle.module.url(forResource: name, withExtension: "php.html", subdirectory: "Fixtures"))
  return try String(contentsOf: url, encoding: .utf8)
}

@Test func menu() throws {
  let html = try fixture("P4LMENU")
  #expect(!InfoParser.isLoginPage(html))
  let menu = try InfoParser.menu(html)
  #expect(menu.studentName.contains("Alex Student"))
  #expect(menu.items.count >= 45)
  #expect(Set(menu.items.map(\.group)).count >= 8)
  #expect(menu.items.contains { $0.href == "/info/p3/DPLIST.php?P3PROG=STU_DPLIST" })
}

@Test func schedule() throws {
  let terms = try InfoParser.schedule(fixture("STUSCHED"))
  #expect(terms.count == 2)
  let fall = try #require(terms.first)
  #expect(fall.semester == "Fall 2026")
  #expect(fall.totalHours == 18)
  #expect(fall.startDate?.obuText == "08/25/2026")
  #expect(fall.endDate?.obuText == "12/17/2026")
  #expect(fall.courses.count == 7)
  let course = try #require(fall.courses.first { $0.code == "CSCI 3103" })
  #expect(course.room == "JSC342")
  #expect(course.meeting.days == [.tue, .thu])
  #expect(course.meeting.startMinute == 840)
  #expect(course.meeting.endMinute == 915)
  #expect(course.credits == 3)
}

@Test func listing() throws {
  let page = try InfoParser.courseListing(fixture("CLASSSCHED"))
  #expect(page.semesters.first(where: \.selected)?.label == "Fall 2026")
  #expect(page.programs.first(where: \.selected)?.value == "RES")
  #expect(page.filterFields.count == 17)
  #expect(page.filterFields.contains(.init(name: "CLSCHL_filt", value: " ")))
  #expect(page.currentPage == 1)
  #expect(page.totalPages == 8)
  #expect(page.offerings.count >= 20)
  let chapel = try #require(page.offerings.first { $0.code == "CHAP 1000" })
  #expect(chapel.enrolled == 998)
  #expect(chapel.openSeats == 1)
  #expect(chapel.meeting.startMinute == 600)
  let honors = try #require(page.offerings.first { $0.code == "HNRS 2161" })
  #expect(honors.isFull)
  #expect(honors.title == "HISTRY/MEDICINE")
  #expect(honors.notes.contains("History of Medicine"))
}

@Test func plans() throws {
  let list = try InfoParser.degreePlans(fixture("DPLIST"))
  #expect(list.map(\.degree) == ["BS", "BA"])
  #expect(list.first?.id == "20260915145047099001")
  let plan = try InfoParser.degreePlan(fixture("DPLAN_primary"), id: "1")
  #expect(plan.major.contains("COMPUTER SCIENCE"))
  #expect(plan.minor == "MATHEMATICS")
  #expect(plan.advisor == "Jeff Matocha")
  #expect(plan.plannedGraduation == "Spring 2029")
  #expect(plan.catalogYear == "2026-27")
  #expect(plan.sections.contains("MAJOR(s)"))
  #expect(plan.courses.count > 50)
  let core = plan.courses.first { $0.code == "CORE 1043" }
  #expect(core?.status == .transfer)
  #expect(core?.transferSource?.contains("NATIONAL PARK COLLEGE") == true)
  let science = plan.courses.first { $0.code == "CORE 2334" }
  #expect(science?.status == .notRequired)
  #expect(science?.notes.contains { $0.contains("PHYS 2054") } == true)
  let second = try InfoParser.degreePlan(fixture("DPLAN_secondary"), id: "2")
  #expect(second.degree == "BACHELOR OF ARTS")
  #expect(second.courses.count > 40)
}

@Test func gradesAndTranscript() throws {
  let grades = try InfoParser.grades(fixture("GRADES"))
  #expect(grades.semester == "Fall 2026")
  #expect(grades.rows.count >= 6)
  let terms = try InfoParser.transcript(fixture("STTRANS"))
  #expect(terms.first?.courses.first?.isTransfer == true)
  let last = try #require(terms.last)
  #expect(last.semester == "Spring 2026")
  #expect(last.chapelCredits == 2)
  #expect(last.cumulativeTotals.earned == 56)
  #expect(last.cumulativeTotals.gpa == 4)
  let allA = Dictionary(uniqueKeysWithValues: grades.rows.map { ($0.id, "A") })
  let projection = GPA.project(rows: grades.rows, picked: allA, latest: last)
  #expect(projection.termGPA == 4)
  #expect(projection.obuGPA == 4)
  #expect(projection.cumulativeGPA == 4)
}

@Test func academics() throws {
  let a = try InfoParser.academicStatus(fixture("GENACADEMIC"))
  #expect(a.classification == "Sophomore")
  #expect(a.artsAttended == 4)
  #expect(a.artsRequired == 12)
  #expect(a.artsYears == [
    .init(year: "2025-26", music: "Done", art: "Done", theater: "Done", survey: "Done"),
    .init(year: "2026-27", music: "Done", art: "Not yet", theater: "Not yet", survey: ""),
  ])
  #expect(!a.honors.isEmpty)
  let subs = try InfoParser.substitutions(fixture("SUBSHEET"))
  #expect(subs.count > 10)
  #expect(subs.contains { $0.info.contains("COLLEGE ALGEBRA") })
}

@Test func campus() throws {
  let h = try InfoParser.housing(fixture("STUSERVINFO"))
  #expect(h.residenceHall == "Sample Hall")
  #expect(h.room == "Room # 204")
  #expect(h.chapelSeat.contains("Row: M"))
  let unassigned = try fixture("STUSERVINFO").replacingOccurrences(of: "Row: M  Seat: 142", with: "Row:   Seat: ")
  #expect(try InfoParser.housing(unassigned).chapelSeat.isEmpty)
  #expect(h.chapelAbsences == 3)
  #expect(h.chapelCredits == 2)
  let box = try InfoParser.postOfficeBox(fixture("USPSBOX"))
  #expect(box.number == "9999")
  #expect(box.combination == ["10","20","30"])
  #expect(box.steps.count == 5)
  #expect(box.steps.first?.hasPrefix("Turn left") == true)
  let profile = try InfoParser.profile(fixture("STUPROFILE"))
  #expect(profile.fullName == "Student, Alex Jordan")
  #expect(profile.preferredName == "Alex")
  #expect(profile.obuBox == "9999")
  #expect(profile.wifi.name == "OUACHITA")
  #expect(profile.wifi.passphrase == "DEMO.pass.01")
  #expect(profile.contacts.first?.relation == "Mother")
  #expect(profile.contacts.count == 2)
}

@Test func finances() throws {
  let a = try InfoParser.account(fixture("FININFO"))
  #expect(a.currentBalance == 0)
  #expect(a.housingDeposit == 50)
  #expect(a.statements.count > 5)
  #expect(a.statements.first?.previousBalance == Decimal(string: "-61.62"))
  let b = try InfoParser.preBill(fixture("REGBILL"))
  #expect(b.totalCharges == 24540)
  #expect(b.totalAid == 24697)
  #expect(b.balanceDue == 0)
  #expect(b.lines.first?.amount == 18300)
  #expect(b.lines.contains { $0.isAid })
}

@Test func jobs() throws {
  let jobs = try InfoParser.jobs(fixture("JOBBOARD"))
  #expect(jobs.count == 15)
  #expect(InfoParser.jobsNextPage(try fixture("JOBBOARD")) == 2)
  #expect(jobs.first?.title == "Academic Success Center Student Worker")
  #expect(jobs.first?.endDate == "02/28/2027")
}

@Test func workStudy() throws {
  let ws = try InfoParser.workStudy(fixture("WS_STUHOURS"))
  #expect(ws.message == nil)
  #expect(ws.totals.supervisor == "Dr. Jordan Faculty")
  #expect(ws.totals.department == "MATH & COMPUTER SCI")
  #expect(ws.totals.hoursPaid == 39.42)
  #expect(ws.totals.amountPaid == 433.62)
  #expect(ws.totals.unpaidHours == 15.27)
  #expect(ws.totals.hoursLeft == 36.22)
  #expect(ws.totals.hourlyRate == 11)
  #expect(ws.entries.count == 22)
  #expect(ws.entries.first?.dateText == "12/04/2026")
  #expect(ws.entries.first?.hours == 2.78)
  #expect(ws.entries.first?.locked == true)
  #expect(ws.previousPage == nil && ws.nextPage == nil)
  let sum = try InfoParser.workStudySummary(fixture("ws_stuhrssummary"))
  #expect(sum.rows.count == 3)
  #expect(sum.rows.first == .init(label: "10/22/2026", hours: 28.14))
  #expect(sum.totals == ws.totals)
}
