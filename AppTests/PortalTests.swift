import Foundation
import InfoKit
import Testing
@testable import BetterINFO

@Suite(.serialized)
@MainActor
struct PortalTests {
  private struct Counts: Decodable {
    let logins, submissions, coursePages, landings: Int
  }

  private let base: URL
  private let store: CredentialStore
  private let cache: PageCache
  private let defaults: UserDefaults
  private let suite = UUID().uuidString

  init() async throws {
    base = try #require(URL(string: "http://127.0.0.1:14173"))
    store = CredentialStore(service: suite)
    cache = PageCache(folder: FileManager.default.temporaryDirectory.appending(path: suite))
    defaults = try #require(UserDefaults(suiteName: suite))
    try await control(#"{"reset":true}"#)
  }

  @discardableResult
  private func control(_ json: String = "{}") async throws -> Counts {
    var request = URLRequest(url: base.appending(path: "__mock"))
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = Data(json.utf8)
    let (data, _) = try await URLSession.shared.data(for: request)
    return try JSONDecoder().decode(Counts.self, from: data)
  }

  private func model(saved: String? = nil) throws -> AppModel {
    if let saved {
      let ok = store.save(Credentials(username: "student", password: saved))
      try #require(ok)
    }
    return AppModel(client: PortalClient(base: base), store: store, cache: cache, defaults: defaults)
  }

  private func clean() {
    store.delete()
    cache.clear()
    defaults.removePersistentDomain(forName: suite)
  }

  @Test func signInAndSignOut() async throws {
    defer { clean() }
    let app = try model()
    await app.signIn(username: "student", password: "tiger", remember: true)
    try #require(app.phase == .ready)
    #expect(store.load()?.username == "student")
    await app.schedule.refresh()
    let terms = try #require(app.schedule.value)
    #expect(terms.count == 2)
    #expect(cache.load("schedule", as: [SemesterSchedule].self) != nil)
    await app.signOut()
    #expect(app.phase == .signedOut)
    #expect(store.load() == nil)
    #expect(defaults.string(forKey: "username") == nil)
    #expect(app.schedule.value == nil)
    #expect(!FileManager.default.fileExists(atPath: cache.folder.path))
  }

  @Test func wrongPassword() async throws {
    defer { clean() }
    let app = try model()
    await app.signIn(username: "student", password: "incorrect", remember: true)
    #expect(app.signInMessage == "Incorrect username or password.")
    #expect(app.phase == .signedOut)
    #expect(store.load() == nil)
  }

  private func simultaneousReads(_ app: AppModel) async throws {
    let tasks = ["P4LMENU.php", "STUSCHED.php", "GRADES.php", "WS_StuHours.php", "CLASSSCHED.php"].map { path in
      Task { try await app.read(path) }
    }
    for task in tasks {
      let html = try await task.value
      #expect(!InfoParser.isLoginPage(html))
    }
  }

  @Test func sharedRenewalAtStartupAndExpiry() async throws {
    defer { clean() }
    let app = try model(saved: "tiger")
    try await control(#"{"latencyMs":20}"#)
    try await simultaneousReads(app)
    let cold = try await control()
    #expect(cold.logins == 1)
    #expect(cold.landings == 3)  // Origin, menu redirect, renewal.
    try await control(#"{"expire":true}"#)
    try await simultaneousReads(app)
    let renewed = try await control()
    #expect(renewed.logins == 2)
    #expect(app.phase == .ready)
  }

  @Test func refusedSavedPasswordIsForgotten() async throws {
    defer { clean() }
    let app = try model(saved: "expired")
    await #expect(throws: PortalError.badCredentials("Incorrect username or password.")) {
      try await app.ensureSession()
    }
    #expect(store.load() == nil)
    #expect(app.phase == .signedOut)
    await #expect(throws: PortalError.signedOut) { try await app.ensureSession() }
    let counts = try await control()
    #expect(counts.logins == 1)
  }

  @Test func manageHours() async throws {
    defer { clean() }
    let app = try model(saved: "tiger")
    let hours = app.workStudy
    await hours.refresh()
    #expect(hours.entries.count == 30)
    await hours.loadOlder()
    #expect(hours.entries.count == 45)
    #expect(!hours.hasOlder)
    let today = CalendarDay(.now)
    let added = try await hours.add(day: today, hours: 3.25)
    #expect(added == .saved)
    let entry = try #require(hours.existing(on: today).first)
    let changed = try await hours.update(entry, day: today, hours: 4.5)
    #expect(changed == .saved)
    let updated = try #require(hours.existing(on: today).first)
    #expect(updated.hours == 4.5)
    let removed = try await hours.delete(updated)
    #expect(removed == .saved)
    #expect(hours.existing(on: today).isEmpty)
    let rejected = try await hours.add(day: CalendarDay(.now.addingTimeInterval(172800)), hours: 2)
    #expect(rejected == .rejected("The date cannot be in the future."))
    let counts = try await control()
    #expect(counts.submissions == 4)
  }

  @Test func sessionExpiresBeforePost() async throws {
    defer { clean() }
    let app = try model(saved: "tiger")
    let hours = app.workStudy
    await hours.refresh()
    let before = try #require(hours.page.value)
    try await control(#"{"expireAfterForm":true}"#)
    let day = CalendarDay(.now)
    let outcome = try await hours.add(day: day, hours: 3.75)
    if case .rejected(let reason) = outcome {
      #expect(!reason.isEmpty)
    } else {
      Issue.record("Expected a rejected submission, got \(outcome)")
    }
    await hours.refresh()
    #expect(hours.page.error == nil)
    #expect(hours.existing(on: day).isEmpty)
    #expect(hours.page.value?.totals.unpaidHours == before.totals.unpaidHours)
    let counts = try await control()
    #expect(counts.submissions == 1)
  }

  @Test func droppedResponseDoesNotRepeatWrite() async throws {
    defer { clean() }
    let app = try model(saved: "tiger")
    try await control(#"{"fail":"submit-timeout"}"#)
    let day = CalendarDay(.now)
    let outcome = try await app.workStudy.add(day: day, hours: 3.75)
    #expect(outcome == .saved || outcome == .unconfirmed)
    let counts = try await control()
    #expect(counts.submissions == 1)
    await app.workStudy.refresh()
    #expect(app.workStudy.existing(on: day).map(\.hours) == [3.75])
  }

  @Test func coursePagesAndSwitching() async throws {
    defer { clean() }
    let app = try model(saved: "tiger")
    let courses = app.courses
    await courses.load(semester: "227", program: "RES")
    let spring = try #require(courses.listing)
    #expect(spring.semester == "227")
    #expect(spring.offerings.map(\.seq) == (1...360).map(String.init))
    #expect(courses.progress == 1)
    let counts = try await control(#"{"latencyMs":60}"#)
    #expect(counts.coursePages == 5)
    let pending = Task { await courses.load(semester: "227") }
    let deadline = ContinuousClock.now + .seconds(5)
    while !(courses.isLoading && courses.progress > 0 && courses.progress < 1) && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    try #require(courses.isLoading && courses.progress > 0 && courses.progress < 1)
    await courses.load(semester: "727", program: "ONL")
    await pending.value
    #expect(courses.error == nil)
    #expect(courses.listing?.semester == "727")
    #expect(courses.listing?.program == "ONL")
    #expect(courses.listing?.offerings.count == 12)
    #expect(courses.listing?.offerings.allSatisfy { $0.term == "Winter Semester" } == true)
  }

  @Test func signOutStopsRenewal() async throws {
    defer { clean() }
    let app = try model(saved: "tiger")
    await app.menu.refresh()
    try await control(#"{"expire":true,"latencyMs":150}"#)
    let refresh = Task { await app.schedule.refresh() }
    try await Task.sleep(for: .milliseconds(400))
    await app.signOut()
    await refresh.value
    try await control(#"{"latencyMs":0}"#)
    try await Task.sleep(for: .milliseconds(300))
    #expect(app.phase == .signedOut)
    #expect(app.schedule.value == nil)
    #expect(!FileManager.default.fileExists(atPath: cache.folder.path))
    await #expect(throws: PortalError.signedOut) { try await app.client.get("P4LMENU.php") }
    await app.signIn(username: "student", password: "tiger", remember: false)
    #expect(app.phase == .ready)
  }

  @Test func signInNeedsTheMenu() async throws {
    defer { clean() }
    let app = try model()
    try await control(#"{"fail":"login-500"}"#)
    await app.signIn(username: "student", password: "incorrect", remember: true)
    #expect(app.phase == .signedOut)
    #expect(app.signInMessage != nil)
    #expect(store.load() == nil)
    try await control(#"{"fail":"login-elsewhere"}"#)
    await app.signIn(username: "student", password: "tiger", remember: true)
    #expect(app.phase == .signedOut)
    #expect(app.signInMessage == PortalError.unreadable.localizedDescription)
    let counts = try await control()
    #expect(counts.logins == 1)
  }

  @Test func signOutStopsUnsentChange() async throws {
    defer { clean() }
    let app = try model(saved: "tiger")
    await app.workStudy.refresh()
    try await control(#"{"latencyMs":200}"#)
    let change = Task { try await app.workStudy.add(day: CalendarDay(.now), hours: 2) }
    try await Task.sleep(for: .milliseconds(300))
    await app.signOut()
    await #expect(throws: PortalError.signedOut) { try await change.value }
    try await control(#"{"latencyMs":0}"#)
    await app.signIn(username: "student", password: "tiger", remember: false)
    let counts = try await control()
    #expect(counts.submissions == 0)
    #expect(app.workStudy.page.value == nil)
  }

  @Test func signOutLetsASentChangeFinish() async throws {
    defer { clean() }
    let app = try model(saved: "tiger")
    await app.workStudy.refresh()
    try await control(#"{"latencyMs":300}"#)
    let day = CalendarDay(.now)
    let change = Task { try await app.workStudy.add(day: day, hours: 2) }
    while try await control().submissions == 0 { try await Task.sleep(for: .milliseconds(5)) }
    await app.signOut()
    #expect(try await change.value == .unconfirmed)
    #expect(app.workStudy.page.value == nil)
    try await control(#"{"latencyMs":0}"#)
    await app.signIn(username: "student", password: "tiger", remember: false)
    await app.workStudy.refresh()
    #expect(app.workStudy.existing(on: day).map(\.hours) == [2])
  }

  @Test func hoursAlreadyOnInfoNeedAnotherLook() async throws {
    defer { clean() }
    let app = try model(saved: "tiger"), other = try model(saved: "tiger")
    let day = CalendarDay(.now)
    await app.workStudy.refresh()
    let elsewhere = try await other.workStudy.add(day: day, hours: 2)
    #expect(elsewhere == .saved)
    await #expect(throws: WorkStudyError.alreadyLogged) { try await app.workStudy.add(day: day, hours: 2) }
    #expect(try await control().submissions == 1)
    #expect(app.workStudy.existing(on: day).count == 1)
    let second = try await app.workStudy.add(day: day, hours: 2)
    #expect(second == .saved)
  }

  @Test func olderDatesAreConfirmed() async throws {
    defer { clean() }
    let app = try model(saved: "tiger")
    let hours = app.workStudy
    await hours.refresh()
    await hours.loadOlder()
    let oldest = try #require(hours.entries.compactMap(\.date).min())
    let day = CalendarDay(oldest.date().addingTimeInterval(-86400 * 3 + 43200))
    let outcome = try await hours.add(day: day, hours: 1.25)
    #expect(outcome == .saved)
    #expect(hours.existing(on: day).map(\.hours) == [1.25])
  }

  @Test func jobsFromEveryPage() async throws {
    defer { clean() }
    let app = try model(saved: "tiger")
    await app.jobs.refresh()
    #expect(app.jobs.value?.count == 30)
  }

  @Test func blocksUnexpectedAutomaticRequests() async throws {
    defer { clean() }
    let client = try model().client
    for path in ["P3LogIn.php", "WS_StuHours.php?task=endmanage", "DPLAN.php?task=Delete", "unknown.php"] {
      await #expect(throws: PortalError.blocked) { try await client.get(path) }
    }
    let counts = try await control()
    #expect(counts.landings == 0)
  }
}
