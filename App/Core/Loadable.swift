import Foundation
import Observation

/// One page of INFO data: the last good value, when it was fetched, and what is happening now.
@Observable final class Loadable<Value: Codable> {
  private(set) var value: Value?
  private(set) var updatedAt: Date?
  private(set) var isLoading = false
  /// Why the last refresh failed. `value` may still hold an older copy.
  private(set) var error: PortalError?

  /// Called whenever a newly read copy is shown.
  @ObservationIgnored var onFresh: (() -> Void)?
  @ObservationIgnored let key: String
  @ObservationIgnored private let cache: PageCache
  @ObservationIgnored private let fetch: () async throws -> Value
  @ObservationIgnored private var running: Task<Void, Never>?
  @ObservationIgnored private var generation = 0

  init(_ key: String, cache: PageCache, fetch: @escaping () async throws -> Value) {
    self.key = key; self.cache = cache; self.fetch = fetch
    if let saved = cache.load(key, as: Value.self) { value = saved.value; updatedAt = saved.savedAt }
  }

  /// Fetches unless the copy is newer than `maxAge` seconds. Safe to call from `.task`.
  func load(maxAge: TimeInterval = 300) async {
    if error == nil, value != nil, let updatedAt, Date.now.timeIntervalSince(updatedAt) < maxAge { return }
    await refresh()
  }

  /// Fetches now. Calls made while one is running share it.
  func refresh() async {
    if let running { return await running.value }
    let mine = generation
    let task = Task {
      isLoading = true
      do {
        let fresh = try await fetch()
        if mine == generation { value = fresh; updatedAt = .now; error = nil; cache.save(fresh, key: key); onFresh?() }
      } catch {
        if mine == generation { self.error = error as? PortalError ?? .unreadable }
      }
      if mine == generation { isLoading = false; running = nil }
    }
    running = task
    await task.value
  }

  /// Shows a copy that was just read elsewhere. A refresh already under way started earlier, so its result is dropped.
  func replace(with fresh: Value) {
    generation += 1; running = nil; isLoading = false
    value = fresh; updatedAt = .now; error = nil
    cache.save(fresh, key: key)
    onFresh?()
  }

  func reset() { generation += 1; running?.cancel(); running = nil; value = nil; updatedAt = nil; error = nil; isLoading = false }
}
