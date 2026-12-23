import Foundation
import Testing
@testable import InfoKit

private let login = """
<div>Banner</div><!DOCTYPE html><title>Login - Info</title>
<form action="P3LogIn.php"><input name=USERID><input name=PASSWD type=password></form>
<div class="error">Please try again.</div>
"""

@Test func loginAndLogout() {
  #expect(InfoParser.isLoginPage(login))
  #expect(InfoParser.loginMessage(login) == "Please try again.")
  #expect(InfoParser.isLoginPage("<form action=P3Login.php><input name=PASSWD></form>"))
  #expect(!InfoParser.isLoginPage("<form action=p3login.php><input name=logout></form>"))
}

@Test(arguments: [login, "<title>Just a moment...</title><div id=menu></div>", "<p>Unexpected response</p>"])
func unexpectedPages(_ html: String) {
  let parsers: [(String) throws -> Any] = [
    InfoParser.menu, InfoParser.schedule, InfoParser.courseListing, InfoParser.workStudy, InfoParser.workStudySummary,
    InfoParser.grades, InfoParser.transcript, InfoParser.academicStatus, InfoParser.substitutions, InfoParser.degreePlans,
    { try InfoParser.degreePlan($0, id: "1") }, InfoParser.housing, InfoParser.postOfficeBox, InfoParser.profile,
    InfoParser.account, InfoParser.preBill, InfoParser.jobs
  ]
  for parser in parsers {
    do { _ = try parser(html); Issue.record("Unexpected page was accepted") }
    catch ParseError.unexpectedPage { }
    catch { Issue.record("Incorrect error type") }
  }
}

@Test func rawHours() throws {
  let html = """
  <div>Banner</div><!DOCTYPE html><div id=contents>
  <a id=prevlinktop class=nondisp>Previous</a><a id=nextlinktop class=nondisp>Next</a>
  <script>
  if (0 > 0) { $(".prevlink").attr("href", "WS_StuHours.php?page=0"); }
  if (30 == 30) { $(".nextlink").attr("href", "WS_StuHours.php?page=2&rnd=33"); }
  </script>
  <table><tr><td><table id=listtable>
  <tr><td><svg aria-label="Locked"><title>Locked</title></svg><td>01/05/2026<td>.68<td><td><td>
  <tr><td><a href="?mode=Change"><image title="Edit"></a><td>01/04/2026<td>8.47 &nbsp;<td><td><td>
  </table></table></div>
  """
  let page = try InfoParser.workStudy(html)
  #expect(page.entries.map(\.hours) == [0.68, 8.47])
  #expect(page.entries.first?.locked == true)
  #expect(page.entries.first?.actions.isEmpty == true)
  #expect(page.entries.last?.actions.first?.label == "Edit")
  #expect(page.previousPage == nil)
  #expect(page.nextPage == 2)
  let second = try InfoParser.workStudy(html.replacingOccurrences(of: "0 > 0", with: "1 > 0")
    .replacingOccurrences(of: "page=0", with: "page=1").replacingOccurrences(of: "30 ==", with: "4 =="))
  #expect(second.previousPage == 1)
  #expect(second.nextPage == nil)
  let rendered = try InfoParser.workStudy("<a id=prevlinktop href='?page=3'></a><a id=nextlinktop href='?page=5'></a>")
  #expect(rendered.previousPage == 3)
  #expect(rendered.nextPage == 5)
}

@Test func formEcho() throws {
  let html = """
  <div class=error>Enter a valid date.</div>
  <form id=changeform action="WS_StuHours.php">
  <input type=hidden name=task value=endmanage><input type=hidden name=old value=" a &amp; b ">
  <input type=hidden name=old value=""><input name=SPDATE value="1/2/2026"><input name=SPHRS value=".5">
  <input type=submit name=mode value="Change"></form>
  """
  let page = try InfoParser.workStudy(html)
  #expect(page.message == "Enter a valid date.")
  var form = try #require(page.form)
  let hidden = [FormField(name: "task", value: "endmanage"), .init(name: "old", value: " a & b "), .init(name: "old", value: "")]
  #expect(form.hiddenFields == hidden)
  let day = try #require(CalendarDay(obu: "1/2/2026"))
  #expect(WorkStudyLogic.deletion(form: form) == nil)
  for mode in ["Change", "Add"] {
    form.mode = mode
    let fields = WorkStudyLogic.submission(form: form, day: day, hours: 2.5)
    #expect(fields == hidden + [.init(name: "SPDATE", value: "01/02/2026"), .init(name: "SPHRS", value: "2.50"), .init(name: "mode", value: mode)])
  }
  for hours in [0, 25.01, Double.nan, Double.infinity] {
    #expect(WorkStudyLogic.submission(form: form, day: day, hours: hours) == nil)
  }
  form.mode = "Delete"
  #expect(WorkStudyLogic.deletion(form: form) == hidden + [.init(name: "SPDATE", value: "1/2/2026"),
    .init(name: "SPHRS", value: ".5"), .init(name: "mode", value: "Delete")])
}

@Test func rawMoney() throws {
  let a = try InfoParser.account("""
  <table><tr><td><table id=displaytable><tr><td>Current Account Balance:<td>($ 1,234.56)
  <tr><td>Housing Deposit Paid:<td>$ -23.45</table></table>
  """)
  #expect(a.currentBalance == Decimal(string: "-1234.56"))
  #expect(a.housingDeposit == Decimal(string: "-23.45"))
}

@Test func rawListing() throws {
  let page = try InfoParser.courseListing("""
  <div class=cs-list><div class=cs-row>
  <div></div><div>1</div><div>ART</div><div>123.5</div><div>Lab <image alt="Note"></div>
  <div>5</div><div><span class=cs-seat-count>4</span> of 5</div><div>1</div><div>B</div><div>Fall</div>
  <div>MWF</div><div>08:30-09:45</div><div>Hall</div><div>Staff</div></div></div>
  """)
  let row = try #require(page.offerings.first)
  #expect(row.title == "Lab")
  #expect(row.credits == 0.5)
  #expect(row.enrolled == 4)
  #expect(row.meeting.days == [.mon, .wed, .fri])
}

@Test func similarPages() throws {
  let grades = try fixture("GRADES")
  let summary = try fixture("ws_stuhrssummary")
  let profile = try fixture("STUPROFILE")
  let menu = try fixture("P4LMENU")
  #expect(throws: ParseError.self) { try InfoParser.schedule(grades) }
  #expect(throws: ParseError.self) { try InfoParser.workStudy(summary) }
  #expect(throws: ParseError.self) { try InfoParser.housing(profile) }
  #expect(throws: ParseError.self) { try InfoParser.profile(menu) }
}

@Test func emptyPages() throws {
  let schedule = try InfoParser.schedule("<div>Student Schedule</div><table id=listtable></table>")
  let listing = try InfoParser.courseListing("<div class=cs-list></div>")
  let workStudy = try InfoParser.workStudy("<div>Work Study - Student Hours</div><table id=listtable></table>")
  #expect(schedule.isEmpty)
  #expect(listing.offerings.isEmpty)
  #expect(workStudy.entries.isEmpty)
}
