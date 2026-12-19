import Foundation
import RBKit

enum HotKeyMigration {
  static let legacyToggleKnobbyKey = "KeyboardShortcuts_toggleKnobby"

  private struct LegacyShortcut: Decodable {
    let carbonKeyCode: Int
    let carbonModifiers: Int
  }

  /// Migrates a shortcut previously saved by `sindresorhus/KeyboardShortcuts`
  /// (`UserDefaults` key `KeyboardShortcuts_toggleKnobby`) into RBKit's `HotKeyManagerClient`.
  /// Always removes the legacy key once processed so the migration runs at most once.
  @MainActor
  static func migrate(
    userDefaults: UserDefaults = .standard,
    hotKeyManager: HotKeyManagerClient = .liveValue,
  ) {
    guard userDefaults.object(forKey: legacyToggleKnobbyKey) != nil else { return }
    defer { userDefaults.removeObject(forKey: legacyToggleKnobbyKey) }

    guard
      hotKeyManager.status(id: .toggleKnobby) == nil,
      let json = userDefaults.string(forKey: legacyToggleKnobbyKey),
      let data = json.data(using: .utf8),
      let legacy = try? JSONDecoder().decode(LegacyShortcut.self, from: data),
      let key = Key(rawValue: legacy.carbonKeyCode)
    else { return }

    let hotKey = HotKey(key: key, modifiers: Modifiers(carbon: legacy.carbonModifiers))
    hotKeyManager.register(hotKey: hotKey, id: .toggleKnobby)
  }
}
