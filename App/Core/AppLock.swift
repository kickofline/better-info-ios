import LocalAuthentication
import Observation
import SwiftUI

/// Optional Face ID (or passcode) lock when the app opens.
@Observable final class AppLock {
  private(set) var isLocked: Bool
  private(set) var isEnabled: Bool
  @ObservationIgnored private var asking = false
  @ObservationIgnored private let defaults: UserDefaults

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    isEnabled = defaults.bool(forKey: "appLock")
    isLocked = defaults.bool(forKey: "appLock")
  }

  func lock() { if isEnabled, !asking { isLocked = true } }

  func unlock() async { if isLocked, await authenticate("Unlock Better INFO") { isLocked = false } }

  /// Asks for Face ID before changing the setting either way. Returns false if it was refused.
  @discardableResult func setEnabled(_ on: Bool) async -> Bool {
    guard on != isEnabled, await authenticate(on ? "Turn on the app lock" : "Turn off the app lock") else { return false }
    isEnabled = on
    defaults.set(on, forKey: "appLock")
    return true
  }

  /// Asks who is holding the phone, whether or not the app lock is on.
  func confirm(_ reason: String) async -> Bool { await authenticate(reason) }

  private func authenticate(_ reason: String) async -> Bool {
    guard !asking else { return false }
    asking = true
    defer { asking = false }
    return (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
  }
}
