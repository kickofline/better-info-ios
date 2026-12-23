import notify
import XCTest

/// Taps through every screen against the mock server and keeps a screenshot of each one.
/// `scripts/walkthrough.sh` runs the lanes side by side. Never point these at the real INFO.
@MainActor class Walkthrough: XCTestCase {
  let app = XCUIApplication()
  var mock: String { ProcessInfo.processInfo.environment["MOCK"] ?? "" }

  override func setUp() async throws {
    continueAfterFailure = true
    XCTAssertTrue(mock.contains("127.0.0.1"))
    try await control(#"{"reset":true}"#)
  }

  func control(_ json: String) async throws {
    var request = URLRequest(url: URL(string: mock + "/__mock")!)
    request.httpMethod = "POST"
    request.httpBody = Data(json.utf8)
    _ = try await URLSession.shared.data(for: request)
  }

  func start(signedIn: Bool = true, now: String? = nil, extra: [String] = []) {
    app.launchArguments = ["-mock", mock] + (now.map { ["-fakeNow", $0] } ?? []) + extra
    app.launchEnvironment = signedIn ? ["INFO_USER": "student", "INFO_PASS": "tiger"] : [:]
    app.launch()
    if signedIn, !extra.contains("-appLock") { XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15)) }
  }

  func pause(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

  func shot(_ name: String, settle: TimeInterval = 0.7) {
    pause(settle)
    let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    picture.name = name
    picture.lifetime = .keepAlways
    add(picture)
  }

  @discardableResult func see(_ text: String, _ seconds: TimeInterval = 8, line: UInt = #line) -> XCUIElement {
    let hit = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    XCTAssertTrue(hit.waitForExistence(timeout: seconds), "Can't see \(text)", line: line)
    return hit
  }

  func button(_ text: String) -> XCUIElement {
    // A tab behind a sheet can share a label with a button on it.
    let exact = app.buttons.matching(identifier: text).allElementsBoundByIndex
    return exact.first(where: \.isHittable) ?? exact.first ?? app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
  }

  func tap(_ text: String, line: UInt = #line) {
    var target = button(text)
    if !target.waitForExistence(timeout: 3) {
      for _ in 0..<6 where !button(text).exists { app.swipeUp(velocity: .slow) }
      target = button(text)
    }
    guard target.waitForExistence(timeout: 3) else { return XCTFail("Can't find \(text)", line: line) }
    for _ in 0..<4 where !target.isHittable { app.swipeUp(velocity: .slow) }
    target.tap()
  }

  func tab(_ name: String) { app.tabBars.buttons[name].firstMatch.tap() }
  func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }
}

@MainActor final class SignInWalkthrough: Walkthrough {
  func testSignInAndSettings() async throws {
    start(signedIn: false)
    if app.tabBars.firstMatch.waitForExistence(timeout: 2) { signOut() }
    shot("01-sign-in")
    let user = app.textFields["Username"], pass = app.secureTextFields["Password"]
    user.tap(); user.typeText("student")
    pass.tap(); pass.typeText("wrong\n")
    see("Incorrect username or password")
    shot("02-wrong-password")
    pass.tap(); pass.typeText("tiger\n")
    XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
    // iOS may offer to keep the password in its own app.
    let notNow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Not Now"]
    if notNow.waitForExistence(timeout: 2) { notNow.tap() } else if app.buttons["Not Now"].exists { app.buttons["Not Now"].tap() }

    // Saved sign-in: a relaunch goes straight in, even after INFO forgets the session.
    app.terminate()
    try await control(#"{"expire":true}"#)
    start(signedIn: false)
    XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
    see("Unpaid hours")
    tab("More"); tap("Settings")
    see("Keep me signed in")
    shot("90-settings")
    app.buttons["Sign Out"].firstMatch.tap()
    see("Sign out of INFO?")
    shot("91-sign-out")
    app.buttons.matching(identifier: "Sign Out").allElementsBoundByIndex.max { $0.frame.minY < $1.frame.minY }?.tap()
    XCTAssertTrue(app.secureTextFields["Password"].waitForExistence(timeout: 8))
  }

  private func signOut() {
    tab("More"); tap("Settings")
    app.buttons["Sign Out"].firstMatch.tap()
    see("Sign out of INFO?")
    app.buttons.matching(identifier: "Sign Out").allElementsBoundByIndex.max { $0.frame.minY < $1.frame.minY }?.tap()
    XCTAssertTrue(app.secureTextFields["Password"].waitForExistence(timeout: 8))
  }

  /// The lock has to cover an open sheet, not only the screen under it.
  func testLockCoversSheet() async throws {
    var token: Int32 = 0
    notify_register_check("com.apple.BiometricKit.enrollmentChanged", &token)
    notify_set_state(token, 1); notify_post("com.apple.BiometricKit.enrollmentChanged")
    let match = { _ = notify_post("com.apple.BiometricKit_Sim.pearl.match") }
    start(extra: ["-appLock", "YES"])
    pause(1)
    allowFaceID()
    match()
    XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 8))
    tab("Hours"); tap("Log Hours")
    see("Estimated pay")
    XCUIDevice.shared.press(.home)
    pause(1)
    app.activate()
    shot("92-locked", settle: 1.2)
    XCTAssertFalse(app.buttons["Cancel"].isHittable)
    match()
    pause(1.5)
    if app.buttons["Unlock"].exists, app.buttons["Unlock"].isHittable { app.buttons["Unlock"].tap(); pause(1); match() }
    XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))
    pause(1)
    XCTAssertTrue(app.buttons["Cancel"].isHittable)
  }

  private func allowFaceID() {
    let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    for name in ["Allow", "OK"] where board.buttons[name].exists { board.buttons[name].tap(); pause(1) }
  }
}

@MainActor final class DayWalkthrough: Walkthrough {
  func testTodayAndSchedule() async throws {
    start(now: "2026-12-10-10-10")
    see("Unpaid hours")
    shot("10-today")
    app.swipeUp()
    for name in ["Show combination", "Show Wi-Fi password"] { tap(name) }
    shot("11-today-revealed")
    tab("Schedule")
    see("credit hours")
    shot("20-schedule-week", settle: 1)
    app.segmentedControls.buttons["List"].tap()
    shot("21-schedule-list")
    app.cells.firstMatch.tap()
    shot("22-class")
    back()
    app.segmentedControls.buttons["Week"].tap()
    tap("Share calendar file")
    shot("23-share-calendar", settle: 2)
  }

  func testTodayWithoutClasses() async throws {
    start()
    see("Unpaid hours")
    shot("12-today-no-classes")
  }
}

@MainActor final class HoursWalkthrough: Walkthrough {
  func testHours() async throws {
    start()
    tab("Hours")
    see("left in your award")
    shot("30-hours")
    tap("Log Hours")
    see("Estimated pay")
    shot("31-log-hours")
    tap("Today")
    app.segmentedControls.buttons["Total Hours"].tap()
    let field = app.textFields["Hours"]
    XCTAssertTrue(field.waitForExistence(timeout: 3))
    clear(field); field.typeText("2.75")
    shot("32-log-hours-total")
    tap("Add 2.75 hours")
    see("Added 2.75 hours", 10)
    XCTAssertTrue(app.navigationBars["Hours"].waitForExistence(timeout: 6))
    pause(1)
    shot("34-hours-with-new-entry")

    tap("Log Hours")
    see("You already have")
    shot("35-duplicate-warning")
    tap("Cancel")

    let mine = app.buttons.matching(NSPredicate(format: "label CONTAINS '2.75 hours, Needs sign-off'")).firstMatch
    XCTAssertTrue(mine.waitForExistence(timeout: 5))
    mine.tap()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    clear(field); field.typeText("3.5")
    shot("36-edit-hours")
    tap("Change to 3.5 hours")
    see("Changed to 3.5 hours", 10)
    XCTAssertTrue(app.navigationBars["Hours"].waitForExistence(timeout: 6))
    pause(1)

    let changed = app.buttons.matching(NSPredicate(format: "label CONTAINS '3.5 hours, Needs sign-off'")).firstMatch
    XCTAssertTrue(changed.waitForExistence(timeout: 5))
    changed.swipeLeft()
    shot("37-swipe-actions")
    app.buttons["Delete"].firstMatch.tap()
    see("This removes the entry from INFO")
    shot("38-delete-hours")
    app.alerts.buttons["Delete"].tap()
    XCTAssertTrue(changed.waitForNonExistence(timeout: 10))

    // INFO refuses the change.
    tap("Log Hours")
    see("Estimated pay")
    if !field.exists { app.segmentedControls.buttons["Total Hours"].tap() }
    clear(field); field.typeText("26")
    see("Enter between 0.01 and 25 hours")
    clear(field); field.typeText("1.5")
    try await control(#"{"fail":"500"}"#)
    tap("Add 1.5 hours")
    see("Nothing was sent")
    shot("39-info-down")
    try await control(#"{"fail":""}"#)
    // INFO's browser check covers the sheet, then the save carries on where it was.
    try await control(#"{"fail":"check"}"#)
    tap("Add 1.5 hours")
    see("Finish the check to continue", 12)
    shot("41-browser-check", settle: 1)
    try await control(#"{"fail":""}"#)
    see("Added 1.5 hours", 15)
    XCTAssertTrue(app.navigationBars["Hours"].waitForExistence(timeout: 6))
    tap("Hours by pay date")
    see("Unpaid")
    shot("40-hours-by-pay-date")
  }

  private func clear(_ field: XCUIElement) {
    if !field.hasKeyboardFocus { field.tap() }
    let text = field.value as? String ?? ""
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: text.count))
  }
}

@MainActor private extension XCUIElement {
  var hasKeyboardFocus: Bool { (value(forKey: "hasKeyboardFocus") as? Bool) ?? false }
}

@MainActor final class CoursesWalkthrough: Walkthrough {
  func testCourses() async throws {
    start(now: "2026-12-10-10-10")
    tab("Courses")
    XCTAssertTrue(app.cells.element(boundBy: 2).waitForExistence(timeout: 20))
    shot("50-courses", settle: 1.5)
    let search = app.searchFields.firstMatch
    if !search.isHittable { app.swipeDown() }
    search.tap(); search.typeText("intro")
    shot("51-course-search", settle: 1)
    let close = app.buttons["Close"].exists ? app.buttons["Close"] : app.buttons["Cancel"]
    if close.exists { close.firstMatch.tap() }
    tap("Filter courses")
    see("Open seats only")
    shot("52-course-filters")
    app.switches["Open seats only"].firstMatch.switches.firstMatch.tap()
    tap("Done")
    shot("53-courses-filtered", settle: 1)
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Save ' AND NOT label CONTAINS 'section'")).firstMatch.tap()
    app.staticTexts["Auditing"].firstMatch.tap()
    see("Seats")
    shot("54-course-detail", settle: 1)
    app.swipeUp()
    shot("55-course-detail-more")
  }
}

@MainActor final class MoreWalkthrough: Walkthrough {
  func testCampus() async throws {
    start()
    tab("More")
    shot("60-more")
    tap("PO box"); see("Copy Combination"); shot("61-po-box")
    let show = button("Show combination")
    XCTAssertTrue(show.waitForExistence(timeout: 3))
    show.tap()
    see("Hide Combination")
    shot("62-po-box-combination")
    back()
    tap("Wi-Fi"); shot("63-wifi", settle: 1)
    tap("Show passphrase")
    shot("64-wifi-shown", settle: 1); back()
    tap("Housing and chapel"); shot("65-housing", settle: 1); back()
    tap("Profile"); shot("66-profile", settle: 1); back()
  }

  func testRecords() async throws {
    start()
    tab("More")
    tap("Grades"); shot("70-grades", settle: 1)
    button("Pick what-if grade").tap(); shot("71-what-if-menu")
    app.buttons["B"].firstMatch.tap(); shot("72-what-if"); back()
    tap("Transcript"); shot("73-transcript", settle: 1); back()
    tap("Degree plan"); shot("74-degree-plans", settle: 1)
    app.cells.firstMatch.tap(); shot("75-degree-plan", settle: 1.2); app.swipeUp(); shot("76-degree-plan-more"); back(); back()
    tap("Arts and honors"); shot("77-arts-and-honors", settle: 1); back()
    tap("Course substitutions"); shot("78-substitutions", settle: 1); back()
  }

  func testMoneyJobsAndPages() async throws {
    start()
    tab("More")
    tap("Account balance"); shot("80-account", settle: 1); back()
    tap("Pre-bill"); shot("81-pre-bill", settle: 1); back()
    tap("Job board"); shot("82-jobs", settle: 1)
    app.cells.firstMatch.tap(); shot("83-job", settle: 1); back(); back()
    tap("All INFO pages"); shot("84-all-pages", settle: 1); back()
    let search = app.searchFields.firstMatch
    if !search.isHittable { app.swipeDown() }
    search.tap(); search.typeText("yearbook"); shot("85-more-search", settle: 1)
    let close = app.buttons["Close"].exists ? app.buttons["Close"] : app.buttons["Cancel"]
    if close.exists { close.firstMatch.tap() }
    tap("Account balance"); tap("Pay or see recent transactions"); shot("86-info-web-page", settle: 2.5)
  }
}
