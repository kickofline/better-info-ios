import Foundation
import Testing
@testable import InfoKit

@Test func calendarAndHours() throws {
  #expect(CalendarDay(obu: "02/29/2025") == nil)
  #expect(CalendarDay(obu: "02/29/2024")?.obuText == "02/29/2024")
  let start = Date(timeIntervalSince1970: 0)
  #expect(WorkStudyLogic.hours(from: start, to: start.addingTimeInterval(8100)) == 2.25)
  #expect(WorkStudyLogic.hours(from: start, to: start.addingTimeInterval(-23*3600)) == 1)
  #expect(WorkStudyLogic.hours(from: start, to: start) == 24)
  #expect(ScheduleLogic.timeText(785) == "1:05 PM")
  #expect(ScheduleLogic.timeText(720) == "12:00 PM")
  #expect(ScheduleLogic.timeText(0) == "12:00 AM")
}

@Test func timesAndConflicts() {
  let a = Meeting("MWF", "10:00 - 10:50")
  #expect(ScheduleLogic.conflicts(a, Meeting("W", "10:45-11:00")))
  #expect(!ScheduleLogic.conflicts(a, Meeting("W", "10:50-11:00")))
  #expect(!ScheduleLogic.conflicts(a, Meeting("TTH", "10:00-11:00")))
  #expect(!ScheduleLogic.conflicts(a, Meeting("W", "TBA")))
  #expect(Meeting("TH", "11:00-12:15").days == [.thu])
  #expect(Meeting("TH", "11:00-12:15").endMinute == 735)
  #expect(Meeting("TBA", "0:00 - 0:00").startMinute == nil)
  #expect(Meeting("TBA", "TBA").days.isEmpty)
  #expect(Meeting("W", "6:00-7:15").endMinute == 1155)
}

@Test func semesterChoiceAndCourses() throws {
  let terms = try InfoParser.schedule(fixture("STUSCHED"))
  let first = try #require(CalendarDay(obu: "08/25/2026"))
  let prior = try #require(CalendarDay(obu: "08/18/2026"))
  #expect(ScheduleLogic.current(terms.reversed(), on: prior)?.semester == "Fall 2026")
  #expect(ScheduleLogic.current(terms, on: first)?.semester == "Fall 2026")
  #expect(ScheduleLogic.courses(in: terms, on: prior).isEmpty)
  let today = ScheduleLogic.courses(in: terms, on: first)
  #expect(today.first?.code == "MATH 3093")
  #expect(today.contains { $0.code == "CSCI 3103" })
}

@Test func calendarExport() throws {
  var term = try #require(InfoParser.schedule(fixture("STUSCHED")).first)
  var course = try #require(term.courses.first { $0.code == "CSCI 3103" })
  course.title = "One, two; three\\four\n" + String(repeating: "🎓", count: 60)
  term.courses = [course]
  let ics = ScheduleLogic.ics(for: term, now: Date(timeIntervalSince1970: 0))
  #expect(ics.contains("DTSTAMP:19700101T000000Z"))
  #expect(ics.contains("DTSTART;TZID=America/Chicago:20260825T140000"))
  #expect(ics.contains("DTEND;TZID=America/Chicago:20260825T151500"))
  #expect(ics.contains("RRULE:FREQ=WEEKLY;BYDAY=TU,TH;UNTIL=20261218T055959Z"))
  #expect(ics.contains("LOCATION:JSC342"))
  #expect(ics.contains("One\\, two\\; three\\\\four\\n"))
  #expect(ics.hasSuffix("END:VCALENDAR\r\n"))
  #expect(ics.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 })
  #expect(ics.replacingOccurrences(of: "\r\n ", with: "").contains(String(repeating: "🎓", count: 60)))
  term.endDate = CalendarDay(obu: "08/31/2026")
  #expect(ScheduleLogic.ics(for: term).contains("UNTIL=20260901T045959Z"))
  term.startDate = nil
  #expect(!ScheduleLogic.ics(for: term).contains("BEGIN:VEVENT"))
}

@Test func points() {
  for grade in ["S", "IP", "CR", "P", "I", "W", ""] { #expect(GPA.points(grade) == nil) }
  #expect(GPA.points(" f ") == 0)
  let row = GradeRow(seq: "1", dept: "ART", number: "1233", title: "Art", midterm: "B", final: "C", instructor: "", credits: 3)
  #expect(GPA.project(rows: [row], picked: [:], latest: nil).termGPA == 2)
  #expect(GPA.project(rows: [row], picked: [row.id: "F"], latest: nil).termHours == 3)
}

@Test func catalog() async {
  let course = await Catalog.course(" art  2323.0 ")
  #expect(course?.title == "Graphic Design")
  #expect(course?.min == 3)
  #expect(await Catalog.course("CSCI 3103") != nil)
  #expect(await Catalog.search("CSCI", limit: 2).count == 2)
  #expect(await Catalog.search("art", limit: -1).isEmpty)
}

@Test func requestPolicy() throws {
  let base = "https://info.obu.edu/info/p3/"
  for path in ["STUSCHED.php?P3PROG=STU_STUSCHED", "DPLAN.php?SMTRCK=123", "CLASSSCHED.php?fromfile=&page=2",
               "WS_StuHours.php?task=beginmanage&mode=Add", "ws_stuhours.php?TASK=BeginManage&task=beginmanage"] {
    let url = try #require(URL(string: base + path))
    #expect(RequestPolicy.allowsAutomaticGet(url))
  }
  for host in ["localhost", "127.0.0.1"] {
    let url = try #require(URL(string: "http://\(host):8123/INFO/P3/GRADES.PHP"))
    #expect(RequestPolicy.allowsAutomaticGet(url))
  }
  for bad in ["http://info.obu.edu", "https://info.obu.edu.example", "https://user@info.obu.edu",
              "https://info.obu.edu:444", "https://evil.example", "https://%69nfo.obu.edu"] {
    let url = try #require(URL(string: bad + "/info/p3/GRADES.php"))
    #expect(!RequestPolicy.allowsAutomaticGet(url))
  }
  for path in ["DROPADDR.php", "dpWizard.php", "SESTUVOTE.php", "PREPREGISTER.php", "GRADES.php?task",
    "DPLAN.php?Task=Refresh", "STTRANS.php?task=beginmanage", "WS_StuHours.php?task=beginmanage&TASK=delete",
    "WS_StuHours.php?task=save&task=beginmanage", "WS_StuHours.php?task=", "WS_StuHours.php?task=unknown",
    "grades.php?%74ask=save", "grades.php?t%2561sk=edit", "grades.php?task%00=save", "grades.php?task[]=save",
    "grades.php?x=1;task=save", "grades.php?x=1%26task=save", "a/../grades.php", "%2e%2e/grades.php", "%67rades.php"] {
    let url = try #require(URL(string: base + path))
    #expect(!RequestPolicy.allowsAutomaticGet(url))
  }
}
