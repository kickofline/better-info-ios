import Foundation
import InfoKit
import Observation

/// App-wide state: who is signed in, and every page of INFO data. Views read this from the environment.
@Observable final class AppModel {
  enum Phase: Equatable { case signedOut, ready }

  private(set) var phase: Phase
  private(set) var isSigningIn = false
  /// Shown on the sign-in screen, for example after a saved password stops working.
  private(set) var signInMessage: String?
  /// True while INFO's own browser check needs to be on screen.
  private(set) var showsBrowserCheck = false
  private(set) var username: String
  /// Started while the phone was locked, so nothing saved could be read. The app replaces this model once it can.
  let isAsleep: Bool

  @ObservationIgnored let client: PortalClient
  @ObservationIgnored private let store: CredentialStore
  @ObservationIgnored private let cache: PageCache
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private var credentials: Credentials?
  @ObservationIgnored private var renewal: Task<Void, Error>?
  /// Sign-out still clearing up. The next sign-in waits for it.
  @ObservationIgnored private var cleanup: Task<Void, Never>?
  @ObservationIgnored private var epoch = 0
  @ObservationIgnored private var active = 0

  let menu: Loadable<PortalMenu>
  let schedule: Loadable<[SemesterSchedule]>
  let workStudy: WorkStudyStore
  let courses: CourseStore
  let grades: Loadable<GradesPage>
  let transcript: Loadable<[TranscriptTerm]>
  let academics: Loadable<AcademicStatus>
  let substitutions: Loadable<[Substitution]>
  let plans: Loadable<[DegreePlanSummary]>
  let housing: Loadable<Housing>
  let postOffice: Loadable<PostOfficeBox>
  let profile: Loadable<StudentProfile>     // includes Wi-Fi
  let account: Loadable<AccountSummary>
  let preBill: Loadable<PreBill>
  let jobs: Loadable<[JobPosting]>
  let dining: DiningStore
  private var planDetails: [String: Loadable<DegreePlan>] = [:]

  init(client: PortalClient, store: CredentialStore = .init(), cache: PageCache = .init(), defaults: UserDefaults = .standard) {
    self.client = client; self.store = store; self.cache = cache; self.defaults = defaults
    let saved = store.load()
    credentials = saved
    isAsleep = store.isLocked || cache.isLocked
    username = saved?.username ?? defaults.string(forKey: "username") ?? ""
    phase = saved == nil ? .signedOut : .ready

    let link = SessionLink()
    func page<T: Codable>(_ key: String, _ path: String, _ parse: @escaping (String) throws -> T) -> Loadable<T> {
      Loadable(key, cache: cache) { try link.parse(key, try await link.read(path), parse) }
    }
    menu = page("menu", "P4LMENU.php", InfoParser.menu)
    schedule = Loadable("schedule", cache: cache) { await Catalog.withFullTitles(try link.parse("schedule", try await link.read("STUSCHED.php?P3PROG=STU_STUSCHED"), InfoParser.schedule)) }
    grades = Loadable("grades", cache: cache) { await Catalog.withFullTitles(try link.parse("grades", try await link.read("GRADES.php?P3PROG=GRADES"), InfoParser.grades)) }
    transcript = page("transcript", "STTRANS.php?P3PROG=STU_STTRANS", InfoParser.transcript)
    academics = page("academics", "GENACADEMIC.php?P3PROG=GENACADEMIC", InfoParser.academicStatus)
    substitutions = page("substitutions", "SUBSHEET.php?P3PROG=SUBSHEET", InfoParser.substitutions)
    plans = page("plans", "DPLIST.php?P3PROG=STU_DPLIST", InfoParser.degreePlans)
    housing = page("housing", "STUSERVINFO.php?P3PROG=STUSERVINFO", InfoParser.housing)
    postOffice = page("postoffice", "USPSBOX.php?P3PROG=USPSBOX", InfoParser.postOfficeBox)
    profile = page("profile", "STUPROFILE.php?P3PROG=STU_STUPROFILE", InfoParser.profile)
    account = page("account", "FININFO.php?View=Student&P3PROG=STU_FININFO", InfoParser.account)
    preBill = page("prebill", "REGBILL.php?type=REGBILL&P3PROG=STU_PREBILL", InfoParser.preBill)
    jobs = Loadable("jobs", cache: cache) {
      var html = try await link.read("JOBBOARD.php?P3PROG=JOBBOARD"), number = 1
      var all = try link.parse("jobs", html, InfoParser.jobs)
      while let next = InfoParser.jobsNextPage(html), next > number, next <= 10 {
        html = try await link.read("JOBBOARD.php?page=\(next)")
        let more = try InfoParser.jobs(html)
        if more.isEmpty || all.suffix(more.count) == more[...] { break }  // INFO sent the same page again
        all += more
        number = next
      }
      return all
    }
    workStudy = WorkStudyStore(cache: cache, link: link)
    courses = CourseStore(cache: cache, link: link)
    dining = DiningStore(defaults: defaults)
    Reports.shared.base = dining.base
    link.model = self
    grades.onFresh = { [weak self] in if let page = self?.grades.value { Task { await Alerts.shared.note(page) } } }
    client.onBrowserCheck = { [weak self] in self?.showsBrowserCheck = $0 }
  }

  func plan(_ id: String) -> Loadable<DegreePlan> {
    if let hit = planDetails[id] { return hit }
    let fresh = Loadable<DegreePlan>("plan-\(id.filter(\.isLetterOrNumber))", cache: cache) { [unowned self] in
      try Reports.shared.watch("plan", try await read("DPLAN.php?SMTRCK=\(id)")) { try InfoParser.degreePlan($0, id: id) }
    }
    planDetails[id] = fresh
    return fresh
  }

  var isPostingGrades: Bool { GradeLogic.isPosting(grades.value, schedules: schedule.value ?? [], on: Campus.day(Campus.clock())) }

  /// Looks for new final grades, only when the student wants to hear about them and INFO is due to post some.
  func checkGrades(maxAge: TimeInterval = 900) async {
    guard phase == .ready, Alerts.shared.tellsGrades, isPostingGrades else { return }
    await grades.load(maxAge: maxAge)
  }

  // MARK: Signing in and out

  /// `remember` keeps the sign-in in the Keychain and signs in automatically from then on.
  func signIn(username: String, password: String, remember: Bool) async {
    guard !isSigningIn else { return }
    isSigningIn = true
    signInMessage = nil
    defer { isSigningIn = false }
    let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
    let entered = Credentials(username: name, password: password)
    await cleanup?.value
    do {
      try await client.signIn(username: name, password: password)
      // The Keychain outlives a deleted app, so what's in it can belong to someone else even when no name is remembered.
      let owner = SharedStore.load(.owner, as: String.self) ?? self.username
      if owner.lowercased() != name.lowercased() { clearData(); _ = dining.forget() }
      SharedStore.save(name, .owner)
      self.username = name
      defaults.set(name, forKey: "username")
      credentials = entered
      if remember { store.save(entered) } else { store.delete() }
      epoch += 1
      phase = .ready
    } catch {
      if error as? PortalError == .unreadable || error as? PortalError == .signInUnfinished { Reports.shared.send("signin", "Sign in page changed", layout: "") }
      signInMessage = (error as? PortalError ?? .offline).localizedDescription
    }
  }

  var remembersSignIn: Bool { store.load() != nil }

  func setRemembersSignIn(_ on: Bool) {
    if on, let credentials { store.save(credentials) } else { store.delete() }
  }

  /// Ends the INFO session and removes the saved sign-in and every saved page from this phone.
  func signOut() async {
    // First, so nothing already running can sign back in or save a page after this.
    client.invalidate()
    let renewing = renewal
    renewal = nil
    renewing?.cancel()
    store.delete()
    credentials = nil
    defaults.removeObject(forKey: "username")
    username = ""
    signInMessage = nil
    phase = .signedOut
    clearData()
    let leaving = dining.forget()
    let earlier = cleanup
    let task = Task {
      await earlier?.value
      _ = try? await renewing?.value
      await client.signOut()
      await leaving.value
    }
    cleanup = task
    await task.value
  }

  private func clearData() {
    // A page still loading keeps its own reference, so each one has to be told to drop its result.
    planDetails.values.forEach { $0.reset() }
    planDetails = [:]
    ["logHours.mode", "logHours.start", "logHours.end", RecentShift.key].forEach(defaults.removeObject)
    DaysOff.shared.clear()
    SharedStore.delete(.snapshot)
    Alerts.shared.forget()
    Task { await ShiftClock.shared.clear() }
    [menu.reset, schedule.reset, grades.reset, transcript.reset, academics.reset, substitutions.reset, plans.reset, housing.reset,
      postOffice.reset, profile.reset, account.reset, preBill.reset, jobs.reset, workStudy.reset, courses.reset].forEach { $0() }
    cache.clear()
  }

  // MARK: Requests

  /// Reads a display page, signing in again once if the session has ended.
  func read(_ path: String) async throws -> String { try await withSession { try await self.client.get(path).html } }

  func withSession<T>(_ work: () async throws -> T) async throws -> T {
    let mine = client.session
    guard phase == .ready else { throw PortalError.signedOut }
    if let renewal { try await renewal.value }
    try client.check(mine)
    let started = epoch
    do {
      let result = try await counted(work)
      try client.check(mine)
      return result
    } catch PortalError.signedOut {
      try client.check(mine)
      try await renew(from: started)
      try client.check(mine)
      let result = try await counted(work)
      try client.check(mine)
      return result
    }
  }

  /// Sends a confirmed work-study change once. Counted so a sign-in can't cut it off, and never repeated.
  /// `session` is the one the student confirmed it in. If they have signed out since, nothing is sent.
  func submitWorkStudy(action: String, fields: [FormField], session: Int) async throws -> String {
    if let renewal { try await renewal.value }
    try client.check(session)
    return try await counted { try await self.client.submitWorkStudy(action: action, fields: fields).html }
  }

  /// Signs in to INFO again and returns the username it accepted, for `use` to act on straight away.
  /// Refuses when something between the phone and INFO could have answered in its place.
  func withFreshSignIn<T>(_ use: (String) async throws -> T) async throws -> T {
    if let renewal { try await renewal.value }
    guard phase == .ready, let credentials else { throw PortalError.signedOut }
    try await renew(from: epoch)
    guard await PublicRoots.vouch(for: client.webView.serverTrust) || client.base != PortalClient.liveBase else { throw PortalError.blocked }
    return try await use(credentials.username)
  }

  /// Makes sure the session is live, for the web pages the app shows directly.
  func ensureSession() async throws { _ = try await read("P4LMENU.php") }

  private func counted<T>(_ work: () async throws -> T) async throws -> T {
    active += 1
    defer { active -= 1 }
    return try await work()
  }

  private func renew(from started: Int) async throws {
    if epoch != started { return }
    if let renewal { return try await renewal.value }
    let mine = client.session
    guard let credentials else { phase = .signedOut; signInMessage = PortalError.signedOut.localizedDescription; throw PortalError.signedOut }
    let task = Task {
      // Signing in loads a new page, which would cut off requests still in flight.
      while active > 0 { try await Task.sleep(for: .milliseconds(40)) }
      try client.check(mine)
      try await client.signIn(username: credentials.username, password: credentials.password)
      try client.check(mine)
      epoch += 1
    }
    renewal = task
    defer { if renewal == task { renewal = nil } }
    do { try await task.value } catch let error as PortalError {
      if client.session == mine, case .badCredentials = error {
        // Never retry a password INFO refused. Repeated failures could lock the account.
        store.delete()
        self.credentials = nil
        signInMessage = "Your saved password no longer works. Enter your current INFO password."
        phase = .signedOut
      }
      throw error
    }
  }
}

/// Lets stores reach the session without owning the model.
final class SessionLink {
  weak var model: AppModel?
  func read(_ path: String) async throws -> String {
    guard let model else { throw PortalError.signedOut }
    return try await model.read(path)
  }
  /// Reads a page, and reports it when INFO has changed it.
  func parse<T>(_ page: String, _ html: String, _ parser: (String) throws -> T) throws -> T { try Reports.shared.watch(page, html, parser) }
}

private extension Character { var isLetterOrNumber: Bool { isLetter || isNumber } }
