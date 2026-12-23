import Foundation
import InfoKit
import Observation
import Security

/// Small values the app shares with its widgets, in a Keychain group only they can read.
/// Never holds the INFO sign-in, PO box combination or Wi-Fi password.
nonisolated enum SharedStore {
  enum Key: String, CaseIterable { case owner, snapshot, shift, daysOff, dining }

  private static let group = Bundle.main.object(forInfoDictionaryKey: "SharedKeychainGroup") as? String

  private static func query(_ key: Key) -> [CFString: Any] {
    var q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.drewdettmer.betterinfo.shared", kSecAttrAccount: key.rawValue]
    if let group { q[kSecAttrAccessGroup] = group }
    return q
  }

  static func load<T: Decodable>(_ key: Key, as _: T.Type) -> T? {
    var q = query(key)
    q[kSecReturnData] = true
    var out: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
    return try? JSONDecoder().decode(T.self, from: data)
  }

  /// Readable while locked, after the first unlock, because Lock Screen widgets draw then.
  @discardableResult static func save<T: Encodable>(_ value: T, _ key: Key) -> Bool {
    guard let data = try? JSONEncoder().encode(value) else { return false }
    let update = SecItemUpdate(query(key) as CFDictionary, [kSecValueData: data] as CFDictionary)
    if update == errSecSuccess { return true }
    var q = query(key)
    q[kSecValueData] = data
    q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
  }

  static func delete(_ key: Key) { SecItemDelete(query(key) as CFDictionary) }
}

/// What widgets draw from.
nonisolated struct Snapshot: Codable, Equatable {
  var schedules: [SemesterSchedule] = []
  var unpaidHours: Double?
  var hoursLeft: Double?
}

/// Days the student has no class although INFO's weekly pattern says so: breaks, holidays, a cancelled day.
@Observable final class DaysOff {
  static let shared = DaysOff()
  private(set) var days: Set<CalendarDay>

  private init() { days = Set(SharedStore.load(.daysOff, as: [CalendarDay].self) ?? []) }

  func contains(_ day: CalendarDay) -> Bool { days.contains(day) }
  func set(_ changed: [CalendarDay], off: Bool) {
    if off { days.formUnion(changed) } else { days.subtract(changed) }
    SharedStore.save(days.sorted(), .daysOff)
  }
  func clear() { days = []; SharedStore.delete(.daysOff) }
  /// Widgets live for a while, so they read again before drawing.
  func reload() { days = Set(SharedStore.load(.daysOff, as: [CalendarDay].self) ?? []) }
}
