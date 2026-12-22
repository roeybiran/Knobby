import Cocoa
import ComposableArchitecture
import RBKit
import RBMenuBarApp
import SwiftUI

final class AppDelegate: RBMenuBarAppDelegate<SettingsView, EmptyView> {

  // MARK: Internal

  override func makeRBMenuBarAppConfig() -> RBMenuBarAppConfig<SettingsView, EmptyView> {
    RBMenuBarAppConfig(
      statusItemImage: .named(.STATUS_ITEM_IMAGE_NAME),
      menuItems: [
        NSMenuItem(
          "Toggle \(String.APP_NAME)",
          selector: #selector(toggleKnobby(_:)),
          target: self,
        ),
      ],
      websiteURL: .WEBSITE,
      acknowledgements: [
        Acknowledgement(name: "Sparkle", url: .SPARKLE_REPO),
        Acknowledgement(name: "The Composable Architecture", url: .TCA_REPO),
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
