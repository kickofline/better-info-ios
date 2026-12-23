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

  func openLog() { tap("Log Hours"); XCTAssertTrue(app.navigationBars["Log Hours"].waitForExistence(timeout: 6)) }
  func answerSystem(_ name: String, _ seconds: TimeInterval = 4) {
    let hit = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons[name].firstMatch
    if hit.waitForExistence(timeout: seconds) { hit.tap(); pause(0.6) }
  }

  func signOut() {
    tab("More"); tap("Settings")
    tap("Sign Out")
    see("Sign out of INFO?")
    app.buttons.matching(identifier: "Sign Out").allElementsBoundByIndex.max { $0.frame.minY < $1.frame.minY }?.tap()
    XCTAssertTrue(app.secureTextFields["Password"].waitForExistence(timeout: 8))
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
    tap("Sign Out")
    see("Sign out of INFO?")
    shot("91-sign-out")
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
    tab("Hours"); openLog()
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
    tap("Show combination")
    shot("11-today-revealed")
    tab("Schedule")
    see("free")
    shot("19-schedule-day", settle: 1)
    tap("Options"); tap("Mark Days Off")
    see("Mark as Off"); tap("Mark as Off")
    shot("24-days-off")
    tap("Done")
    see("Put Classes Back")
    shot("25-day-off")
    tap("Put Classes Back")
    see("free")
    app.segmentedControls.buttons["Week"].tap()
    see("credit hours")
    shot("20-schedule-week", settle: 1)
    app.segmentedControls.buttons["List"].tap()
    shot("21-schedule-list")
    app.cells.firstMatch.tap()
    shot("22-class")
    back()
    tap("Options"); tap("Share Calendar File")
    shot("23-share-calendar", settle: 2)
  }

  func testTodayWithoutClasses() async throws {
    start()
    see("Unpaid hours")
    shot("12-today-no-classes")
  }

  func testDining() async throws {
    start()
    tab("More"); tap("Dining")
    see("Flex Bucks and meals")
    shot("13-connect-dining")
    tap("Connect Dining")
    XCTAssertTrue(app.tabBars.buttons["Dining"].waitForExistence(timeout: 12))
    app.tabBars.buttons["Dining"].tap()
    see("212.40"); see("Any 10 Meal Plan")
    shot("14-dining", settle: 1)
    tab("Today"); see("Flex Bucks")
    app.swipeUp()
    shot("15-today-with-flex")
    // The connection survives a relaunch.
    app.terminate(); start()
    XCTAssertTrue(app.tabBars.buttons["Dining"].waitForExistence(timeout: 5))
    app.tabBars.buttons["Dining"].tap()
    tap("Options"); tap("Disconnect Dining")
    app.buttons["Disconnect"].firstMatch.tap()
    XCTAssertTrue(app.tabBars.buttons["Courses"].waitForExistence(timeout: 5))
  }

  /// After finals Flex Bucks takes the plan away. That's a message, not an empty screen.
  func testDiningBetweenSemesters() async throws {
    try await control(#"{"dining":"none"}"#)
    start()
    tab("More"); tap("Dining"); tap("Connect Dining")
    XCTAssertTrue(app.tabBars.buttons["Dining"].waitForExistence(timeout: 12))
    app.tabBars.buttons["Dining"].tap()
    see("No dining plan right now")
    shot("19-dining-no-plan")
    try await control(#"{"dining":"ended"}"#)
    app.terminate(); start()
    XCTAssertTrue(app.tabBars.buttons["Dining"].waitForExistence(timeout: 5))
    app.tabBars.buttons["Dining"].tap()
    app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.25)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.95)))
    see("Fall 2026, as of Nov 24")
    shot("19-dining-ended", settle: 1)
    tab("Today"); see("Fall 2026, as of Nov 24")
    shot("19-today-ended")
  }

  func testDiningGuest() async throws {
    try await control(#"{"dining":"guest"}"#)
    start()
    tab("More"); tap("Dining"); tap("Connect Dining")
    see("Tap ADD at the bottom", 15)
    let field = app.webViews.textFields.element(boundBy: 1)
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertEqual(field.value as? String, "k3m9x2p7q4w8t5r6n1vb@stu.exposed")
    shot("16-flex-guest")
    try await control(#"{"dining":"arrived"}"#)
    XCTAssertTrue(app.tabBars.buttons["Dining"].waitForExistence(timeout: 15))
  }
}

@MainActor final class HoursWalkthrough: Walkthrough {
  func testHours() async throws {
    start()
    tab("Hours")
    see("left in your award")
    shot("30-hours")
    openLog()
    shot("31-log-hours")
    tap("Enter Total Hours Instead")
    let field = app.textFields["Hours"]
    XCTAssertTrue(field.waitForExistence(timeout: 3))
    clear(field); field.typeText("2.75")
    shot("32-log-hours-total")
    tap("Add 2.75 hours")
    see("Added 2.75 hours", 10)
    XCTAssertTrue(app.navigationBars["Hours"].waitForExistence(timeout: 6))
    pause(1)
    shot("34-hours-with-new-entry")

    openLog()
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
    openLog()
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
    tap("Pay dates")
    see("Paid so far")
    shot("40-hours-by-pay-date")
  }

  func testShift() async throws {
    start()
    tap("Start Shift"); answerSystem("Allow")
    see("On shift since")
    shot("42-on-shift", settle: 1.5)
    XCUIDevice.shared.press(.home)
    shot("43-dynamic-island", settle: 4)
    app.activate()
    tap("End Shift")
    XCTAssertTrue(app.navigationBars["Log Hours"].waitForExistence(timeout: 6))
    see("From the shift you timed")
    shot("44-shift-hours")
    tap("Cancel")
    see("Shift not added yet")
    shot("45-shift-not-added")
    tap("Add Hours")
    XCTAssertTrue(app.navigationBars["Log Hours"].waitForExistence(timeout: 6))
    tap("Add 0.25 hours")
    see("Added 0.25 hours", 10)
    see("Start Shift", 6)
  }

  /// INFO accepts the hours and goes down before it answers.
  func testUnconfirmedSave() async throws {
    start()
    tab("Hours"); openLog()
    try await control(#"{"fail":"submit-lost"}"#)
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add ' AND label CONTAINS ' for '")).firstMatch.tap()
    see("Check before trying again", 15)
    shot("46-unconfirmed")
    tap("Check My Hours")
    see("may not be saved")
    app.terminate(); start()
    tab("Hours")
    let card = see("may not be saved")
    shot("47-unverified", settle: 1)
    try await control(#"{"fail":""}"#)
    tap("Check INFO")
    XCTAssertTrue(card.waitForNonExistence(timeout: 10))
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
    XCUIDevice.shared.system.open(URL(string: "betterinfo://schedule")!); answerSystem("Open", 2)
    XCTAssertTrue(app.segmentedControls.buttons["Week"].waitForExistence(timeout: 6))
    tab("More")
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
    tap("Arts engagement"); shot("77-arts", settle: 1); back()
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

@MainActor final class ExtrasWalkthrough: Walkthrough {
  /// Off until it's turned on, then on the Lock Screen and in the Dynamic Island before and during class.
  func testCountdown() async throws {
    let offer = ["-alerts.offered", "NO"]
    start(now: "2026-12-10-10-50", extra: offer)
    see("Count down to class?")
    shot("26-countdown-offer")
    lockScreen("no-countdown", keep: false) { XCTAssertFalse(self.sees("Starts in")) }
    app.activate()
    tap("Turn On"); answerSystem("Allow")
    lockScreen("27-countdown-before") { XCTAssertTrue(self.sees("Starts in")) }
    app.activate()
    XCUIDevice.shared.press(.home)
    shot("28-countdown-island", settle: 3)
    app.terminate(); start(now: "2026-12-10-11-20", extra: offer)
    pause(2)
    lockScreen("29-countdown-during") { XCTAssertTrue(self.sees("Ends in")) }
    app.activate()
    tab("More"); tap("Settings")
    app.switches["Class countdown"].firstMatch.switches.firstMatch.tap()
    pause(2)
    lockScreen("no-countdown", keep: false) { XCTAssertFalse(self.sees("Ends in")) }
    app.activate()
  }

  /// Scheduled ahead: it opens by itself 15 minutes before class, with the app closed.
  func testCountdownOpensByItself() async throws {
    start(now: "2026-12-10-10-44", extra: ["-alerts.offered", "NO"])
    tap("Turn On"); answerSystem("Allow")
    pause(1)
    XCUIDevice.shared.press(.home)
    app.terminate()
    let alert = board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'in 15 minutes' OR label CONTAINS 'Starts in'")).firstMatch
    XCTAssertTrue(alert.waitForExistence(timeout: 75))
    shot("17-countdown-opens", settle: 0.5)
    pause(6)
    lockScreen("17-countdown-opened") { XCTAssertTrue(self.sees("Starts in")) }
  }

  /// Nothing runs when class begins, but the countdown has to turn over to the end.
  /// iOS won't redraw it sooner than two minutes after it starts, so this begins three minutes ahead.
  func testCountdownTurnsOver() async throws {
    start(now: "2026-12-10-10-57", extra: ["-alerts.offered", "NO"])
    tap("Turn On"); answerSystem("Allow")
    pause(1)
    XCUIDevice.shared.press(.home)
    app.terminate()
    pause(185)
    lockScreen("18-countdown-turned-over") { XCTAssertTrue(self.sees("Ends in")) }
  }

  func testFinals() async throws {
    start(now: "2027-04-28-13-55")
    see("Finals start in 5 days")
    shot("93-finals-soon")
    tap("Finals start")
    see("No set exam time")
    shot("94-finals")
    app.terminate(); start(now: "2027-05-03-07-50")
    see("Final: University Physics I")
    shot("95-finals-day")
    tab("Schedule")
    app.segmentedControls.buttons["Day"].tap()
    see("Final: University Physics I")
    shot("96-finals-schedule")
  }

  func testWithoutWorkStudy() async throws {
    try await control(#"{"employed":false}"#)
    start()
    XCTAssertTrue(app.tabBars.buttons["Grades"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.tabBars.buttons["Hours"].exists)
    XCTAssertFalse(app.buttons["Log Hours"].exists)
    see("Row M, Seat 142")
    shot("97-no-work-study")
    tab("More"); tap("Tab bar")
    shot("98-tab-bar")
    tap("Remove Courses")
    pause(1)
    tap("Add PO Box")
    XCTAssertTrue(app.tabBars.buttons["PO Box"].waitForExistence(timeout: 4))
    shot("99-tab-bar-changed")
    app.tabBars.buttons["PO Box"].tap()
    see("Copy Combination")
    app.terminate(); start()
    XCTAssertTrue(app.tabBars.buttons["PO Box"].waitForExistence(timeout: 5))
    tab("More"); tap("Tab bar"); tap("Use the Usual Tabs")
    XCTAssertTrue(app.tabBars.buttons["Grades"].waitForExistence(timeout: 4))
  }

  func testGradeAlert() async throws {
    start()
    tab("More"); tap("Grades")
    tap("Notify Me About Final Grades"); answerSystem("Allow")
    try await control(#"{"posted":1}"#)
    app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.25)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.95)))
    let banner = board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Final grade posted'")).firstMatch
    XCTAssertTrue(banner.waitForExistence(timeout: 8))
    shot("79-grade-alert", settle: 0.3)
  }

  /// INFO moves a page's columns around. That page says so, and the others carry on.
  func testChangedPage() async throws {
    start()
    signOut()  // so there's no saved copy to fall back on
    app.terminate()
    try await control(#"{"changed":"stusched"}"#)
    start()
    see("Couldn't load your classes")
    see("Open on INFO")
    see("Row M, Seat 142")
    shot("87-changed-today")
    tab("Schedule")
    see("INFO changed this page")
    shot("88-changed-schedule")
    try await control(#"{"changed":""}"#)
    tap("Try Again")
    XCTAssertTrue(app.segmentedControls.buttons["Day"].waitForExistence(timeout: 8))
  }

  private func sees(_ text: String) -> Bool {
    let hit = board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    if hit.waitForExistence(timeout: 3) { return true }
    return false
  }

  private var board: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

  private func lockScreen(_ name: String, keep: Bool = true, check: () -> Void) {
    let lock = NSSelectorFromString("pressLockButton")
    XCUIDevice.shared.perform(lock)
    pause(1.5)
    XCUIDevice.shared.perform(lock)
    if keep { shot(name, settle: 2) } else { pause(2) }
    check()
    // Unlock again.
    XCUIDevice.shared.press(.home)
    pause(1)
  }
}

/// Puts each widget on the Home Screen and photographs it with real data from the app.
@MainActor final class WidgetWalkthrough: Walkthrough {
  func testWidgets() async throws {
    start()
    tab("More"); tap("Dining")
    if button("Connect Dining").waitForExistence(timeout: 3) { tap("Connect Dining") }
    XCTAssertTrue(app.tabBars.buttons["Dining"].waitForExistence(timeout: 12))
    tab("Hours"); see("left in your award")
    XCUIDevice.shared.press(.home)
    pause(1)
    XCUIDevice.shared.press(.home)
    let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    for page in 0..<5 { addWidget(board, page: page) }
    let done = board.buttons["Done"].firstMatch
    if done.waitForExistence(timeout: 3) { done.tap() }
    shot("48-widgets", settle: 4)
  }

  private func addWidget(_ board: XCUIApplication, page: Int) {
    if !board.buttons["Edit"].firstMatch.exists { board.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.72)).press(forDuration: 2) }
    guard board.buttons["Edit"].firstMatch.waitForExistence(timeout: 4) else { return XCTFail("No Edit button") }
    board.buttons["Edit"].firstMatch.tap()
    board.buttons["Add Widget"].firstMatch.tap()
    let search = board.searchFields.firstMatch
    guard search.waitForExistence(timeout: 6) else { return XCTFail("No widget search") }
    search.tap(); search.typeText("Better INFO")
    let hit = board.descendants(matching: .any).matching(NSPredicate(format: "label == 'Better INFO' AND NOT elementType == 49")).allElementsBoundByIndex.last { $0.isHittable && $0.frame.minY < 500 }
    pause(1)
    hit?.tap()
    pause(1.5)
    for _ in 0..<page { board.swipeLeft(); pause(0.6) }
    shot("49-gallery-\(page)")
    let add = board.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).allElementsBoundByIndex.last { $0.isHittable }
    add?.tap()
    pause(1.5)
  }
}
