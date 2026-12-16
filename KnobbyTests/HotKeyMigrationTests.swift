import Carbon
import Foundation
import RBKit
import Testing

@testable import Knobby

@MainActor
@Suite("HotKeyMigration")
struct HotKeyMigrationTests {

  private func makeIsolatedDefaults() -> (UserDefaults, String) {
    let suiteName = "com.roeybiran.KnobbyTests.migration.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    return (defaults, suiteName)
  }

  @Test("Migrates a valid KeyboardShortcuts JSON payload and removes the legacy key")
  func migratesValidShortcut() {
    let (defaults, suiteName) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }

    // ⌃⌥⇧⌘J: kVK_ANSI_J (0x26 = 38), cmdKey|shiftKey|optionKey|controlKey (256+512+2048+4096 = 6912)
    let carbonModifiers = cmdKey | shiftKey | optionKey | controlKey
    defaults.set(
      #"{"carbonKeyCode":\#(kVK_ANSI_J),"carbonModifiers":\#(carbonModifiers)}"#,
      forKey: HotKeyMigration.legacyToggleKnobbyKey,
    )

    var registered: (HotKey, HotKey.ID)?
    var manager = HotKeyManagerClient()
    manager.register = { hotKey, id in registered = (hotKey, id) }
    manager.status = { _ in nil }

    HotKeyMigration.migrate(userDefaults: defaults, hotKeyManager: manager)

    #expect(registered?.0 == HotKey(key: .j, modifiers: [.control, .option, .shift, .command]))
    #expect(registered?.1 == .toggleKnobby)
    #expect(defaults.object(forKey: HotKeyMigration.legacyToggleKnobbyKey) == nil)
  }

  @Test("Does not overwrite an already-registered RBKit shortcut")
  func preservesExistingRBKitShortcut() {
    let (defaults, suiteName) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }

    defaults.set(
      #"{"carbonKeyCode":\#(kVK_ANSI_K),"carbonModifiers":\#(cmdKey)}"#,
      forKey: HotKeyMigration.legacyToggleKnobbyKey,
    )

    var didRegister = false
    let existing = HotKey(key: .a, modifiers: [.command])
    var manager = HotKeyManagerClient()
    manager.register = { _, _ in didRegister = true }
    manager.status = { _ in .registered(existing) }

    HotKeyMigration.migrate(userDefaults: defaults, hotKeyManager: manager)

    #expect(!didRegister)
    #expect(defaults.object(forKey: HotKeyMigration.legacyToggleKnobbyKey) == nil)
  }

  @Test("Clears legacy disabled boolean value without registering")
  func clearsDisabledLegacyShortcut() {
    let (defaults, suiteName) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }

    defaults.set(false, forKey: HotKeyMigration.legacyToggleKnobbyKey)

    var didRegister = false
    var manager = HotKeyManagerClient()
    manager.register = { _, _ in didRegister = true }
    manager.status = { _ in nil }

    HotKeyMigration.migrate(userDefaults: defaults, hotKeyManager: manager)

    #expect(!didRegister)
    #expect(defaults.object(forKey: HotKeyMigration.legacyToggleKnobbyKey) == nil)
  }

  @Test("Ignores unknown key codes and removes the legacy key")
  func ignoresUnknownKeyCode() {
    let (defaults, suiteName) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }

    defaults.set(
      #"{"carbonKeyCode":9999,"carbonModifiers":\#(cmdKey)}"#,
      forKey: HotKeyMigration.legacyToggleKnobbyKey,
    )

    var didRegister = false
    var manager = HotKeyManagerClient()
    manager.register = { _, _ in didRegister = true }
    manager.status = { _ in nil }

    HotKeyMigration.migrate(userDefaults: defaults, hotKeyManager: manager)

    #expect(!didRegister)
    #expect(defaults.object(forKey: HotKeyMigration.legacyToggleKnobbyKey) == nil)
  }

  @Test("No-ops when no legacy key exists")
  func noOpWhenAbsent() {
    let (defaults, suiteName) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }

    var didCheckStatus = false
    var manager = HotKeyManagerClient()
    manager.status = { _ in
      didCheckStatus = true
      return nil
    }

    HotKeyMigration.migrate(userDefaults: defaults, hotKeyManager: manager)

    #expect(!didCheckStatus)
  }

}
