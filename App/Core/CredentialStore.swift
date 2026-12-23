import Foundation
import Security

struct Credentials: Codable, Equatable { var username: String; var password: String }

/// The saved sign-in. It stays in this iPhone's Keychain, is readable only while unlocked, and never syncs or backs up.
struct CredentialStore {
  var service = "com.drewdettmer.betterinfo.signin"

  private var query: [CFString: Any] {
    [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "obu"]
  }

  func load() -> Credentials? {
    var q = query
    q[kSecReturnData] = true
    var out: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
    return try? JSONDecoder().decode(Credentials.self, from: data)
  }

  /// The phone is locked, so a saved sign-in can't be read, or even ruled out.
  var isLocked: Bool { SecItemCopyMatching((query.merging([kSecReturnData: true]) { $1 }) as CFDictionary, nil) == errSecInteractionNotAllowed }

  @discardableResult func save(_ credentials: Credentials) -> Bool {
    guard let data = try? JSONEncoder().encode(credentials) else { return false }
    delete()
    var q = query
    q[kSecValueData] = data
    q[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
  }

  func delete() { SecItemDelete(query as CFDictionary) }
}
