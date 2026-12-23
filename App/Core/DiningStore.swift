import CryptoKit
import DeviceCheck
import Foundation
import Observation

/// Flex Bucks and meals, read through stu.exposed. Off until the student connects it.
@Observable final class DiningStore {
  private(set) var link: DiningLink?
  private(set) var isConnecting = false
  private(set) var isRefreshing = false
  /// Why the last connection or refresh failed.
  private(set) var problem: String?

  @ObservationIgnored let base: URL
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var refreshing: Task<Void, Never>?

  static let live = URL(string: "https://stu.exposed")!

  init(defaults: UserDefaults) {
    var base = Self.live
    #if DEBUG
    if !defaults.bool(forKey: "live") { base = defaults.string(forKey: "mock").flatMap(URL.init(string:)) ?? URL(string: "http://localhost:4173")! }
    #endif
    self.base = base
    link = SharedStore.load(.dining, as: DiningLink.self).flatMap { $0.base == base ? $0 : nil }
  }

  var report: DiningReport? { link?.report }
  var dining: DiningReport.Dining? { report?.dining }
  var status: DiningReport.Status? { link == nil ? nil : report?.status ?? .loading }
  /// Dining gets its own tab once there is something to show in it.
  var hasTab: Bool { dining != nil }
  /// The address to add as a Flex Bucks guest, while setup is waiting for it.
  var guestEmail: String? { status == .waiting ? report?.guest_email : nil }

  // MARK: Connecting

  private struct Connection: Decodable { var token: String; var guest_email: String? }

  /// Uses the guest login stu.exposed already has for this student. If there is none, gets an address to add as a guest.
  func connect(_ model: AppModel) async {
    guard !isConnecting else { return }
    isConnecting = true
    problem = nil
    let mine = generation
    defer { isConnecting = false }
    do {
      let made: Connection
      do { made = try await prove(model) } catch let error as PortalError { throw error } catch is Unproven { made = try await post("api/app/devices", [:]) }
      guard mine == generation else { return await Self.drop(DiningLink(token: made.token, base: base)) }
      if let old = link { Task { await Self.drop(old) } }
      let report = DiningReport(status: made.guest_email == nil ? .loading : .waiting, guest_email: made.guest_email)
      save(DiningLink(token: made.token, base: base, report: report))
      if made.guest_email == nil { await refresh() }
    } catch {
      problem = (error as? PortalError)?.localizedDescription ?? "Couldn't reach stu.exposed. Try again."
    }
  }

  private struct Unproven: Error {}

  /// The student ID is never taken on trust: Apple vouches that this is the real app, and the app vouches that INFO just
  /// accepted this username. The password isn't part of it.
  private func prove(_ model: AppModel) async throws -> Connection {
    struct Challenge: Decodable { var challenge: String }
    let challenge = try await (post("api/app/challenge", [:]) as Challenge).challenge
    return try await model.withFreshSignIn { username in
      let claim = String(decoding: try JSONEncoder().encode(["challenge": challenge, "username": username.lowercased()]), as: UTF8.self)
      var body = ["client_data": claim]
      let service = DCAppAttestService.shared
      if service.isSupported {
        do {
          let key = try await service.generateKey()
          body["key_id"] = key
          body["attestation"] = try await service.attestKey(key, clientDataHash: Data(SHA256.hash(data: Data(claim.utf8)))).base64EncodedString()
        } catch { throw Unproven() }
      } else {
        #if DEBUG
        body["key_id"] = "debug"; body["attestation"] = "debug"  // simulators can't attest; only the mock takes this
        #else
        throw Unproven()
        #endif
      }
      return try await self.post("api/app/connect", body)
    }
  }

  private func post<T: Decodable>(_ path: String, _ body: [String: String]) async throws -> T {
    var request = URLRequest(url: base.appending(path: path))
    request.httpMethod = "POST"
    request.httpBody = try JSONEncoder().encode(body)
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.timeoutInterval = 20
    let (data, response) = try await DiningLink.session.data(for: request)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    if status == 403 { throw Unproven() }
    guard status == 201 || status == 200 else { throw URLError(.badServerResponse) }
    return try JSONDecoder().decode(T.self, from: data)
  }

  // MARK: Reading

  func load(maxAge: TimeInterval = 900) async {
    guard link != nil else { return }
    if status == .ready, let updated = report?.updatedAt, Date.now.timeIntervalSince(updated) < maxAge { return }
    await refresh()
  }

  /// Asks the server to read Flex Bucks again and waits for the new numbers. Calls made meanwhile share it.
  func refresh() async {
    if let refreshing { return await refreshing.value }
    let task = Task {
      isRefreshing = true
      defer { isRefreshing = false; refreshing = nil }
      await read(refresh: true)
      for _ in 0..<30 where status == .loading && problem == nil {
        try? await Task.sleep(for: .seconds(2))
        await read(refresh: false)
      }
    }
    refreshing = task
    await task.value
  }

  /// Whether the guest invite has arrived yet.
  func checkInvite() async {
    await read(refresh: false)
    if status == .loading { await refresh() }
  }

  private func read(refresh: Bool) async {
    guard var current = link else { return }
    do {
      let fresh = try await current.fetch(refresh: refresh)
      guard link?.token == current.token else { return }
      problem = nil
      guard let fresh else { return save(nil) }
      // Keep the last numbers on screen while new ones load.
      var report = fresh
      if report.dining == nil { report.dining = current.report?.dining; report.updated = current.report?.updated }
      current.report = report
      save(current)
    } catch { problem = "Couldn't reach stu.exposed. Try again." }
  }

  private func save(_ new: DiningLink?) {
    link = new
    if let new { SharedStore.save(new, .dining) } else { SharedStore.delete(.dining) }
    WidgetRefresh.dining()
  }

  // MARK: Leaving

  /// Removes everything from this phone now. The task finishes once the server has forgotten the phone too.
  @discardableResult func forget() -> Task<Void, Never> {
    generation += 1
    let old = link
    problem = nil
    save(nil)
    return Task { if let old { await Self.drop(old) } }
  }

  private static func drop(_ link: DiningLink) async {
    var request = URLRequest(url: link.base.appending(path: "api/app/devices"))
    request.httpMethod = "DELETE"
    request.timeoutInterval = 10
    request.setValue("Bearer \(link.token)", forHTTPHeaderField: "Authorization")
    _ = try? await DiningLink.session.data(for: request)
  }
}
