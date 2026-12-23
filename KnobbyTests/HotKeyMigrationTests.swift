import Carbon
import Dependencies
import Foundation
import RBKit
import Testing

@testable import Knobby

@MainActor
@Suite("HotKeyMigration")
struct HotKeyMigrationTests {

  @Test
  func `Migrates a valid KeyboardShortcuts JSON payload and removes the legacy key`() {
    let carbonModifiers = cmdKey | shiftKey | optionKey | controlKey
    let payload = #"{"carbonKeyCode":\#(kVK_ANSI_J),"carbonModifiers":\#(carbonModifiers)}"#
    let removedKey = LockIsolated<String?>(nil)
    let registered = LockIsolated<(HotKey, HotKey.ID)?>(nil)

    withDependencies {
      $0.userDefaultsClient.object = { key in
        key == HotKeyMigration.legacyToggleKnobbyKey ? payload : nil
      }
      $0.userDefaultsClient.string = { key in
        key == HotKeyMigration.legacyToggleKnobbyKey ? payload : nil
      }
      $0.userDefaultsClient.removeObject = { key in
        removedKey.setValue(key)
      }
      $0.hotKeyManagerClient.status = { _ in nil }
      $0.hotKeyManagerClient.register = { hotKey, id in
        registered.setValue((hotKey, id))
      }
    } operation: {
      HotKeyMigration.migrate()
    }

    #expect(registered.value?.0 == HotKey(key: .j, modifiers: [.control, .option, .shift, .command]))
    #expect(registered.value?.1 == .toggleKnobby)
    #expect(removedKey.value == HotKeyMigration.legacyToggleKnobbyKey)
  }

  @Test
  func `Does not overwrite an already-registered RBKit shortcut`() {
    let payload = #"{"carbonKeyCode":\#(kVK_ANSI_K),"carbonModifiers":\#(cmdKey)}"#
    let removedKey = LockIsolated<String?>(nil)
    let didRegister = LockIsolated(false)
    let existing = HotKey(key: .a, modifiers: [.command])

    withDependencies {
      $0.userDefaultsClient.object = { key in
        key == HotKeyMigration.legacyToggleKnobbyKey ? payload : nil
      }
      $0.userDefaultsClient.removeObject = { key in
        removedKey.setValue(key)
      }
      $0.hotKeyManagerClient.status = { _ in .registered(existing) }
      $0.hotKeyManagerClient.register = { _, _ in didRegister.setValue(true) }
    } operation: {
      HotKeyMigration.migrate()
    }

    #expect(!didRegister.value)
    #expect(removedKey.value == HotKeyMigration.legacyToggleKnobbyKey)
  }

  @Test
  func `Clears legacy disabled boolean value without registering`() {
    let removedKey = LockIsolated<String?>(nil)
    let didRegister = LockIsolated(false)

    withDependencies {
      $0.userDefaultsClient.object = { key in
        key == HotKeyMigration.legacyToggleKnobbyKey ? false : nil
      }
      $0.userDefaultsClient.string = { _ in nil }
      $0.userDefaultsClient.removeObject = { key in
        removedKey.setValue(key)
      }
      $0.hotKeyManagerClient.status = { _ in nil }
      $0.hotKeyManagerClient.register = { _, _ in didRegister.setValue(true) }
    } operation: {
      HotKeyMigration.migrate()
    }

    #expect(!didRegister.value)
    #expect(removedKey.value == HotKeyMigration.legacyToggleKnobbyKey)
  }

  @Test
  func `Ignores unknown key codes and removes the legacy key`() {
    let payload = #"{"carbonKeyCode":9999,"carbonModifiers":\#(cmdKey)}"#
    let removedKey = LockIsolated<String?>(nil)
    let didRegister = LockIsolated(false)

    withDependencies {
      $0.userDefaultsClient.object = { key in
        key == HotKeyMigration.legacyToggleKnobbyKey ? payload : nil
      }
      $0.userDefaultsClient.string = { key in
        key == HotKeyMigration.legacyToggleKnobbyKey ? payload : nil
      }
      $0.userDefaultsClient.removeObject = { key in
        removedKey.setValue(key)
      }
      $0.hotKeyManagerClient.status = { _ in nil }
      $0.hotKeyManagerClient.register = { _, _ in didRegister.setValue(true) }
    } operation: {
      HotKeyMigration.migrate()
    }

    #expect(!didRegister.value)
    #expect(removedKey.value == HotKeyMigration.legacyToggleKnobbyKey)
  }

  @Test
  func `No-ops when no legacy key exists`() {
    let didCheckStatus = LockIsolated(false)

    withDependencies {
      $0.userDefaultsClient.object = { _ in nil }
      $0.hotKeyManagerClient.status = { _ in
        didCheckStatus.setValue(true)
        return nil
      }
    } operation: {
      HotKeyMigration.migrate()
    }

    #expect(!didCheckStatus.value)
  }

}
