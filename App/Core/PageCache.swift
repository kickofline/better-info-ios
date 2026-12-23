import Foundation

/// Last good copy of each page, so the schedule, PO box and Wi-Fi password open offline.
/// Files are encrypted while the phone is locked, excluded from backups, and removed on sign-out.
struct PageCache {
  struct Stamped<T: Codable>: Codable { var savedAt: Date; var value: T }
  let folder: URL

  init(folder: URL = .applicationSupportDirectory.appending(path: "Pages", directoryHint: .isDirectory)) { self.folder = folder }

  private func file(_ key: String) -> URL { folder.appending(path: key + ".json") }

  func load<T: Codable>(_ key: String, as _: T.Type) -> Stamped<T>? {
    guard let data = try? Data(contentsOf: file(key)) else { return nil }
    return try? JSONDecoder().decode(Stamped<T>.self, from: data)
  }

  /// Pages are saved but can't be opened because the phone is locked.
  var isLocked: Bool {
    guard let saved = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first else { return false }
    return (try? Data(contentsOf: saved)) == nil
  }

  func save<T: Codable>(_ value: T, key: String) {
    guard let data = try? JSONEncoder().encode(Stamped(savedAt: .now, value: value)) else { return }
    var dir = folder
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var flags = URLResourceValues()
    flags.isExcludedFromBackup = true
    try? dir.setResourceValues(flags)
    try? data.write(to: file(key), options: [.atomic, .completeFileProtection])
  }

  func clear() { try? FileManager.default.removeItem(at: folder) }
}
