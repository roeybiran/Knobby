import Cocoa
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
      leadingGeneralSettingsView: SettingsView(),
      showsPreferredScreenSetting: true,
    )
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)

    hotKeyManager.start()
    HotKeyMigration.migrate(userDefaults: .standard, hotKeyManager: hotKeyManager)

    hotKeyTask = Task { [weak self, hotKeyManager] in
      for await event in hotKeyManager.presses(.toggleKnobby) where event == .keyDown {
        self?.toggleKnobby(nil)
      }
    }
  }

  func applicationWillTerminate(_: Notification) {
    hotKeyTask?.cancel()
    hotKeyManager.stop()
  }

  func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
    hudWindowController.show()
    NSApplication.shared.activate()
    return false
  }

  @objc
  func toggleKnobby(_: Any?) {
    hudWindowController.toggle()
  }

  // MARK: Private

  private let hudWindowController = HUDWindowController(model: Model())
  private let hotKeyManager = HotKeyManagerClient.liveValue
  private var hotKeyTask: Task<Void, Never>?

}
