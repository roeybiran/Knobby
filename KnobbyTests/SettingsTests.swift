import ComposableArchitecture
import Foundation
import ServiceManagement
import Synchronization
import Testing

@testable import Knobby

@MainActor
@Suite("Settings")
struct SettingsTests {

  @Test("Toggling Launch at Login registers and unregisters via LoginItemClient")
  func launchAtLoginToggle() async {
    let status = Mutex<SMAppService.Status>(.notRegistered)

    let store = TestStore(initialState: Settings.State()) {
      Settings()
    } withDependencies: {
      $0.loginItemClient.status = { status.withLock { $0 } }
      $0.loginItemClient.register = { status.withLock { $0 = .enabled } }
      $0.loginItemClient.unregister = { status.withLock { $0 = .notRegistered } }
    }

    await store.send(.launchAtLoginToggled(true)) {
      $0.launchesAtLogin = true
    }

    await store.send(.launchAtLoginToggled(false)) {
      $0.launchesAtLogin = false
    }
  }

  @Test("Failure to register Launch at Login surfaces an error alert")
  func launchAtLoginError() async {
    struct RegistrationError: LocalizedError {
      var errorDescription: String? { "Permission denied" }
    }

    let store = TestStore(initialState: Settings.State()) {
      Settings()
    } withDependencies: {
      $0.loginItemClient.status = { .notRegistered }
      $0.loginItemClient.register = { throw RegistrationError() }
    }

    await store.send(.launchAtLoginToggled(true)) {
      $0.launchAtLoginError = "Permission denied"
    }

    await store.send(.alertDismissed) {
      $0.launchAtLoginError = nil
    }
  }

  @Test("Syncing with system reflects external changes")
  func syncWithSystem() async {
    let store = TestStore(initialState: Settings.State()) {
      Settings()
    } withDependencies: {
      $0.loginItemClient.status = { .enabled }
    }

    await store.send(.syncedWithSystem(showsMenuBarExtra: false)) {
      $0.launchesAtLogin = true
      $0.showsMenuBarExtra = false
    }
  }

}
