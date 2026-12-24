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
        )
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
    controlsWindow = ControlsWindow(store: store)
    store.send(.appLaunched)
    HotKeyMigration.migrate()
  }

  @objc
  func applicationWillTerminate(_: Notification) {
    store.send(.appWillTerminate)
  }

  @objc
  func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
    let wasVisible = store.isVisible
    store.send(.toggleRequested)
    if !wasVisible {
      nsApplicationClient.activate()
    }
    return false
  }

  @objc
  func toggleKnobby(_: Any?) {
    store.send(.toggleRequested)
  }

  // MARK: Private

  @Dependency(\.nsApplicationClient) private var nsApplicationClient

  private let store = Store(initialState: ControlsFeature.State()) {
    ControlsFeature()
  }

  private var controlsWindow: ControlsWindow?

}
