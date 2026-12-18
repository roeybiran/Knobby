import Cocoa
import ComposableArchitecture
import RBKit
import RBMenuBarApp
import SwiftUI

final class AppDelegate: RBMenuBarAppDelegate<SettingsView, EmptyView> {

  // MARK: Internal

  override func makeRBMenuBarAppConfig() -> RBMenuBarAppConfig<SettingsView, EmptyView> {
    RBMenuBarAppConfig(
      statusItemImage: .named("MenuBarExtra"),
      menuItems: [
        NSMenuItem(
          "Toggle \(appName)",
          selector: #selector(toggleKnobby(_:)),
          target: self,
        ),
      ],
      websiteURL: URL(string: "https://github.com/roeybiran/Knobby")!,
      acknowledgements: [
        Acknowledgement(name: "Sparkle", url: URL(string: "https://github.com/sparkle-project/Sparkle")!),
        Acknowledgement(
          name: "The Composable Architecture",
          url: URL(string: "https://github.com/pointfreeco/swift-composable-architecture")!,
        ),
      ],
      leadingGeneralSettingsView: SettingsView(),
      showsPreferredScreenSetting: true,
    )
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)
    controlsWindowController = ControlsWindowController(store: store)
    store.send(.appLaunched)
    HotKeyMigration.migrate(userDefaults: .standard, hotKeyManager: .liveValue)
  }

  func applicationWillTerminate(_: Notification) {
    store.send(.appWillTerminate)
  }

  func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
    store.send(.reopenRequested)
    NSApplication.shared.activate()
    return false
  }

  @objc
  func toggleKnobby(_: Any?) {
    store.send(.toggleRequested)
  }

  // MARK: Private

  private let store = Store(initialState: ControlsFeature.State()) {
    ControlsFeature()
  }

  private var controlsWindowController: ControlsWindowController?

}
