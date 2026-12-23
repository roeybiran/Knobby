import Dependencies
import Foundation
import RBKit

enum HotKeyMigration {

  // MARK: Internal

  nonisolated static let legacyToggleKnobbyKey = "KeyboardShortcuts_toggleKnobby"

  @MainActor
  static func migrate() {
    @Dependency(\.userDefaultsClient) var userDefaultsClient
    @Dependency(\.hotKeyManagerClient) var hotKeyManagerClient

    guard userDefaultsClient.object(forKey: legacyToggleKnobbyKey) != nil else { return }
    defer { userDefaultsClient.removeObject(forKey: legacyToggleKnobbyKey) }

    guard
      hotKeyManagerClient.status(.toggleKnobby) == nil,
      let json = userDefaultsClient.string(forKey: legacyToggleKnobbyKey),
      let data = json.data(using: .utf8),
      let legacy = try? JSONDecoder().decode(LegacyShortcut.self, from: data),
      let key = Key(rawValue: legacy.carbonKeyCode)
    else { return }

    let hotKey = HotKey(key: key, modifiers: Modifiers(carbon: legacy.carbonModifiers))
    hotKeyManagerClient.register(hotKey, .toggleKnobby)
  }

  // MARK: Private

  private struct LegacyShortcut: Decodable {
    let carbonKeyCode: Int
    let carbonModifiers: Int
  }

}
