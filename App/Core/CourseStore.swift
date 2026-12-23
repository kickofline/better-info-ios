import Foundation
import InfoKit
import Observation

/// The public course listing for one semester at a time.
@Observable final class CourseStore {
  struct Listing: Codable { var semesters: [SelectOption]; var programs: [SelectOption]; var semester: String; var program: String; var offerings: [CourseOffering] }

  private(set) var listing: Listing?
  private(set) var updatedAt: Date?
  private(set) var isLoading = false
  /// 0...1 while pages load.
  private(set) var progress = 0.0
  private(set) var error: PortalError?
  @ObservationIgnored private let cache: PageCache
  @ObservationIgnored private let link: SessionLink
  @ObservationIgnored private var task: Task<Void, Never>?
  @ObservationIgnored private var generation = 0

  init(cache: PageCache, link: SessionLink) {
    self.cache = cache; self.link = link
    if let saved = cache.load("courses", as: Listing.self) { listing = saved.value; updatedAt = saved.savedAt }
  }

  func loadIfNeeded(maxAge: TimeInterval = 900) async {
    if let updatedAt, error == nil, Date.now.timeIntervalSince(updatedAt) < maxAge { return }
    // INFO may default to a short winter or summer term. Start with the one the student is registered for.
    var registered: String?
    if listing == nil, let model = link.model {
      await model.schedule.load()
      registered = ScheduleLogic.current(model.schedule.value ?? [], on: CalendarDay(.now))?.semester
    }
    await load(semester: listing?.semester, program: listing?.program, named: registered)
  }

  /// Loads every page for a semester (nil keeps INFO's default). A newer call replaces an older one.
  func load(semester: String? = nil, program: String? = nil, named: String? = nil) async {
    generation += 1
    let mine = generation
    let previous = task
    previous?.cancel()
    let next = Task {
      await previous?.value  // INFO keeps the search in the session, so two loads must not overlap.
      guard mine == generation else { return }
      isLoading = true; progress = 0; error = nil
      do {
        let fresh = try await fetchAll(semester: semester, program: program, named: named)
        if mine == generation { listing = fresh; updatedAt = .now; cache.save(fresh, key: "courses") }
      } catch is CancellationError {
      } catch { if mine == generation { self.error = error as? PortalError ?? .unreadable } }
      if mine == generation { isLoading = false }
    }
    task = next
    await next.value
  }

  private func fetchAll(semester: String?, program: String?, named: String?) async throws -> Listing {
    guard let model = link.model else { throw PortalError.signedOut }
    var page = try link.parse("courses", try await link.read("CLASSSCHED.php?P3PROG=STU_CLASSSCHED"), InfoParser.courseListing)
    let wantedSemester = semester.flatMap { s in page.semesters.first { $0.value == s }?.value }
      ?? named.flatMap { name in page.semesters.first { $0.label == name }?.value } ?? page.semesters.first(where: \.selected)?.value ?? ""
    let wantedProgram = program ?? page.programs.first(where: \.selected)?.value ?? ""
    func matches(_ p: CourseListingPage) -> Bool {
      (p.semesters.first(where: \.selected)?.value ?? "") == wantedSemester && (p.programs.first(where: \.selected)?.value ?? "") == wantedProgram
    }
    if !matches(page) || page.currentPage != 1 {
      let fields = page.filterFields.map { f in
        switch f.name {
        case "task": FormField(name: "task", value: "filter")
        case "SEM_filt": FormField(name: f.name, value: wantedSemester)
        case "MLLOC_filt": FormField(name: f.name, value: wantedProgram)
        default: f.name.hasSuffix("_filt") ? FormField(name: f.name, value: "") : f
        }
      }
      let html = try await model.withSession { try await model.client.searchCourses(fields: fields).html }
      page = try link.parse("courses", html, InfoParser.courseListing)
      guard matches(page) else { throw PortalError.unreadable }
    }
    var all = page.offerings
    let total = min(page.totalPages, 40)
    progress = 1 / Double(max(total, 1))
    if total > 1 {
      for n in 2...total {
        try Task.checkCancellation()
        let next = try link.parse("courses", try await link.read("CLASSSCHED.php?fromfile=&page=\(n)"), InfoParser.courseListing)
        guard matches(next), next.currentPage == n else { throw PortalError.unreadable }
        all += next.offerings
        progress = Double(n) / Double(total)
      }
    }
    var seen = Set<String>()
    return Listing(semesters: page.semesters, programs: page.programs, semester: wantedSemester, program: wantedProgram,
      offerings: all.filter { seen.insert($0.id).inserted })
  }

  func reset() { generation += 1; task?.cancel(); listing = nil; updatedAt = nil; error = nil; isLoading = false }
}
