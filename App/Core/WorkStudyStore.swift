import Foundation
import InfoKit
import Observation

/// Work-study hours: the list, and the only place the app changes anything on INFO.
@Observable final class WorkStudyStore {
  enum Outcome: Equatable {
    case saved
    /// INFO answered with an error message.
    case rejected(String)
    /// The request went out but the entry couldn't be found afterwards. The student should check before trying again.
    case unconfirmed
  }

  /// A change that was sent to INFO, and what the list looks like once it's there.
  /// Saved before sending, so it survives the app closing before INFO answers.
  struct Sent: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case add, change, delete }
    var id = UUID()
    var kind: Kind
    var day: CalendarDay
    var hours: Double
    /// Entries with this date and these hours before it was sent.
    var before: Int
    /// When the timed shift these hours came from started. That shift isn't offered again while this is open.
    var shift: Date?

    func isDone(in list: [WorkStudyEntry]) -> Bool {
      let now = WorkStudyStore.count(list, day, hours)
      return kind == .delete ? now < before : now > before
    }
  }

  let page: Loadable<WorkStudyPage>
  let summary: Loadable<WorkStudySummary>
  /// Older entries loaded after the first page.
  private(set) var older: [WorkStudyEntry] = []
  private(set) var isLoadingOlder = false
  private(set) var olderFailed = false
  private(set) var isSubmitting = false
  /// Changes INFO never confirmed. Each stays until it shows up in the list or the student dismisses it.
  private(set) var unverified: [Sent]
  @ObservationIgnored private let cache: PageCache
  private var olderNext: Int?
  private var loadedOlder = false
  /// Goes up whenever the first page is replaced, so older pages requested before that are dropped.
  @ObservationIgnored private var listVersion = 0
  @ObservationIgnored private let link: SessionLink

  init(cache: PageCache, link: SessionLink) {
    self.link = link
    self.cache = cache
    unverified = cache.load("unverified", as: [Sent].self)?.value ?? []
    page = Loadable("workstudy", cache: cache) { try link.parse("workstudy", try await link.read("WS_STUHOURS.php?P3PROG=WS_STUHOURS"), InfoParser.workStudy) }
    summary = Loadable("workstudy-summary", cache: cache) { try link.parse("workstudy-summary", try await link.read("ws_stuhrssummary.php"), InfoParser.workStudySummary) }
    // Older entries only line up with the first page they were loaded after.
    page.onFresh = { [weak self] in
      guard let self else { return }
      dropOlder()
      if !isSubmitting, let page = page.value { settle(with: page.entries, isWhole: page.nextPage == nil) }
    }
  }

  var entries: [WorkStudyEntry] { (page.value?.entries ?? []) + older }
  var hasOlder: Bool { (loadedOlder ? olderNext : page.value?.nextPage) != nil }

  /// False for a student without a work-study job: INFO's page is empty, or isn't the hours page at all.
  var isOffered: Bool {
    guard let value = page.value else { return page.error != .unreadable }
    return !value.entries.isEmpty || !unverified.isEmpty || value.totals.hoursPaid + value.totals.unpaidHours + value.totals.availableHours + value.totals.hoursLeft > 0
  }

  func refresh() async { await page.refresh() }

  private func dropOlder() { older = []; loadedOlder = false; olderNext = nil; olderFailed = false; listVersion += 1 }

  func loadOlder() async {
    guard !isLoadingOlder, let next = loadedOlder ? olderNext : page.value?.nextPage else { return }
    isLoadingOlder = true
    olderFailed = false
    defer { isLoadingOlder = false }
    let version = listVersion
    do {
      let more = try link.parse("workstudy", try await link.read("WS_StuHours.php?page=\(next)"), InfoParser.workStudy)
      guard version == listVersion else { return }
      let offset = entries.count
      older += more.entries.map { var e = $0; e.index += offset; return e }
      olderNext = more.nextPage.flatMap { $0 > next ? $0 : nil }
      loadedOlder = true
    } catch { if version == listVersion { olderFailed = true } }
  }

  /// Entries already on that date, to warn before adding a second one.
  func existing(on day: CalendarDay) -> [WorkStudyEntry] { entries.filter { $0.date == day } }

  // MARK: Unverified changes

  private func keep(_ list: [Sent]) { if list != unverified { unverified = list; cache.save(list, key: "unverified") } }

  /// Whether the list has every entry on that day. It starts at the newest entry.
  private static func covers(_ day: CalendarDay, _ list: [WorkStudyEntry], isWhole: Bool) -> Bool {
    isWhole || list.compactMap(\.date).min().map { $0 < day } ?? false
  }

  /// Drops the changes this list proves. A missing row only proves a delete when the list covers its day.
  private func settle(with list: [WorkStudyEntry], isWhole: Bool) {
    let done = unverified.filter { $0.isDone(in: list) && ($0.kind != .delete || Self.covers($0.day, list, isWhole: isWhole)) }
    keep(unverified.filter { !done.contains($0) })
    if let start = ShiftClock.shared.current?.start, done.contains(where: { $0.shift == start }) { Task { await ShiftClock.shared.clear() } }
  }

  /// The hours of this shift went to INFO, which never confirmed them.
  func isUnverified(_ shift: Shift) -> Bool { unverified.contains { $0.shift == shift.start } }

  enum Check { case found, missing, unclear }

  /// Reads INFO back past the change.
  func verify(_ sent: Sent) async throws -> Check {
    let session = link.model?.client.session
    let fresh = try await list(since: sent.day)
    guard session == link.model?.client.session, !isSubmitting else { throw PortalError.signedOut }
    show(fresh)
    settle(with: fresh.entries, isWhole: fresh.next == nil)
    if !unverified.contains(where: { $0.id == sent.id }) { return .found }
    return Self.covers(sent.day, fresh.entries, isWhole: fresh.next == nil) ? .missing : .unclear
  }

  func dismiss(_ sent: Sent) { keep(unverified.filter { $0.id != sent.id }) }

  // MARK: Changes. Each call sends exactly one request and never repeats it.

  func add(day: CalendarDay, hours: Double, shift: Date? = nil) async throws -> Outcome {
    // A save whose answer got lost may already be on INFO. If the date holds more than the student saw, show them first.
    let seen = existing(on: day).count
    return try await change(openingForm: "WS_StuHours.php?task=beginmanage&mode=Add", mode: "add", since: day,
      sending: { Sent(kind: .add, day: day, hours: hours, before: Self.count($0, day, hours), shift: shift) },
      allowed: { list in list.filter { $0.date == day }.count <= seen ? nil : .alreadyLogged },
      fields: { WorkStudyLogic.submission(form: $0, day: day, hours: hours) })
  }

  func update(_ entry: WorkStudyEntry, day: CalendarDay, hours: Double) async throws -> Outcome {
    guard let href = entry.editHref else { throw PortalError.blocked }
    return try await change(openingForm: href, mode: "change", entry: entry, since: min(day, entry.date ?? day),
      // An identical entry may already have been on that date, so the new values alone prove nothing.
      sending: { before in
        let unchanged = entry.date == day && abs(entry.hours - hours) < 0.005
        return Sent(kind: .change, day: day, hours: hours, before: unchanged ? 0 : Self.count(before, day, hours))
      },
      fields: { WorkStudyLogic.submission(form: $0, day: day, hours: hours) })
  }

  func delete(_ entry: WorkStudyEntry) async throws -> Outcome {
    guard let href = entry.deleteHref, let day = entry.date else { throw PortalError.blocked }
    return try await change(openingForm: href, mode: "delete", entry: entry, since: day,
      sending: { Sent(kind: .delete, day: day, hours: entry.hours, before: Self.count($0, day, entry.hours)) },
      fields: { WorkStudyLogic.deletion(form: $0) })
  }

  private func change(openingForm path: String, mode: String, entry: WorkStudyEntry? = nil, since day: CalendarDay,
    sending: ([WorkStudyEntry]) -> Sent, allowed: ([WorkStudyEntry]) -> WorkStudyError? = { _ in nil },
    fields: (WorkStudyForm) -> [FormField]?) async throws -> Outcome {
    guard !isSubmitting, let model = link.model else { throw PortalError.blocked }
    isSubmitting = true
    defer { isSubmitting = false }
    // The change belongs to whoever confirmed it. Signing out stops it before it is sent.
    let session = model.client.session
    // Compare the same list before and after. The form page can leave out the row being changed.
    let before = try await list(since: day)
    try model.client.check(session)
    settle(with: before.entries, isWhole: before.next == nil)
    if let problem = allowed(before.entries) { show(before); throw problem }
    let opened = try InfoParser.workStudy(try await link.read(path))
    try model.client.check(session)
    guard let form = opened.form else {
      if let message = opened.message { return .rejected(message) }
      throw PortalError.unreadable
    }
    guard form.mode.lowercased().hasPrefix(mode), let body = fields(form) else { throw PortalError.unreadable }
    // The list may be an old copy. Don't touch the entry unless it is still the one the student picked.
    if let entry, !Self.matches(form, entry) { show(before); throw WorkStudyError.entryChanged }

    let sent = sending(before.entries)
    keep(unverified + [sent])
    let answer: WorkStudyPage?
    do {
      let html = try await model.submitWorkStudy(action: form.action, fields: body, session: session)
      answer = try? InfoParser.workStudy(html)
    } catch PortalError.signedOut where model.client.session == session {
      dismiss(sent)
      return .rejected("Your session ended before INFO saved the change. Try again.")
    } catch PortalError.needsBrowserCheck {
      dismiss(sent)
      throw PortalError.needsBrowserCheck  // stopped before it reached INFO
    } catch {
      // A lost response can still mean the change was saved. Check the list without resubmitting.
      answer = nil
    }
    guard model.client.session == session, let after = try? await list(since: day), model.client.session == session else { return .unconfirmed }
    show(after)
    settle(with: after.entries, isWhole: after.next == nil)
    if !unverified.contains(where: { $0.id == sent.id }) { return .saved }
    if let message = answer?.message { dismiss(sent); return .rejected(message) }
    return .unconfirmed
  }

  private struct Snapshot { var first: WorkStudyPage; var older: [WorkStudyEntry] = []; var next: Int?
    var entries: [WorkStudyEntry] { first.entries + older }
  }

  /// Reads the list from the newest entry back past `day`, so every entry on that date is included.
  private func list(since day: CalendarDay) async throws -> Snapshot {
    let first = try link.parse("workstudy", try await link.read("WS_STUHOURS.php?P3PROG=WS_STUHOURS"), InfoParser.workStudy)
    var all = Snapshot(first: first, next: first.nextPage)
    for _ in 0..<20 {
      let dates = all.entries.compactMap(\.date)
      let newestFirst = zip(dates, dates.dropFirst()).allSatisfy { $0 >= $1 }
      guard let next = all.next, !newestFirst || dates.last.map({ $0 >= day }) ?? true else { break }
      let more = try link.parse("workstudy", try await link.read("WS_StuHours.php?page=\(next)"), InfoParser.workStudy)
      let offset = all.entries.count
      all.older += more.entries.map { var e = $0; e.index += offset; return e }
      all.next = more.nextPage.flatMap { $0 > next ? $0 : nil }
    }
    return all
  }

  private func show(_ fresh: Snapshot) {
    page.replace(with: fresh.first)  // also drops older entries
    if !fresh.older.isEmpty { older = fresh.older; olderNext = fresh.next; loadedOlder = true }
  }

  private static func matches(_ form: WorkStudyForm, _ entry: WorkStudyEntry) -> Bool {
    let day = CalendarDay(obu: form.dateText), hours = Double(form.hoursText.trimmingCharacters(in: .whitespaces))
    return (day == nil || day == entry.date) && (hours == nil || abs((hours ?? 0) - entry.hours) < 0.005)
  }

  private static func count(_ list: [WorkStudyEntry], _ day: CalendarDay, _ hours: Double) -> Int {
    list.filter { $0.date == day && abs($0.hours - hours) < 0.005 }.count
  }

  func reset() { unverified = []; page.reset(); summary.reset(); dropOlder() }
}

enum WorkStudyError: LocalizedError {
  case entryChanged, alreadyLogged
  var errorDescription: String? {
    switch self {
    case .entryChanged: "This entry is different on INFO now, so nothing was sent. Your list has been updated."
    case .alreadyLogged: "INFO already has hours on this date that weren't in your list. Check them below, then add these only if they're separate."
    }
  }
}

extension WorkStudyEntry {
  private func href(_ mode: String) -> String? { actions.first { $0.href.range(of: "mode=\(mode)", options: .caseInsensitive) != nil }?.href }
  var editHref: String? { locked ? nil : href("Change") }
  var deleteHref: String? { locked ? nil : href("Delete") }
}
