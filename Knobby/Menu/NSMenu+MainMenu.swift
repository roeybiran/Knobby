import AppKit

extension NSMenu {
  convenience init(_ title: String, @MenuBuilder builder: () -> [NSMenuItem] = { [] }) {
    self.init(title: title)
    items = builder()
  }

  static func mainMenu(settingsTarget: AnyObject?) -> NSMenu {
    NSMenu(appName) {
      NSMenuItem(appName) {
        NSMenuItem(
          "About \(appName)",
          selector: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
          target: NSApplication.shared,
        )
        NSMenuItem.separator()
        NSMenuItem(
          "Settings…",
          selector: #selector(AppDelegate.orderFrontSettingsWindow(_:)),
          target: settingsTarget,
          keyEquivalent: ",",
        )
        NSMenuItem.separator()
        NSMenuItem.servicesMenu()
        NSMenuItem.separator()
        NSMenuItem("Hide \(appName)", selector: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        NSMenuItem(
          "Hide Others",
          selector: #selector(NSApplication.hideOtherApplications(_:)),
          keyEquivalent: "h",
          modifierMask: [.option, .command],
        )
        NSMenuItem("Show All", selector: #selector(NSApplication.unhideAllApplications(_:)))
        NSMenuItem.separator()
        NSMenuItem("Quit \(appName)", selector: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
      }
      NSMenuItem("File") {
        NSMenuItem("Close", selector: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
      }
      NSMenuItem("Edit") {
        NSMenuItem("Undo", selector: Selector(("undo:")), keyEquivalent: "z")
        NSMenuItem("Redo", selector: Selector(("redo:")), keyEquivalent: "Z")
        NSMenuItem.separator()
        NSMenuItem("Cut", selector: #selector(NSText.cut(_:)), keyEquivalent: "x")
        NSMenuItem("Copy", selector: #selector(NSText.copy(_:)), keyEquivalent: "c")
        NSMenuItem("Paste", selector: #selector(NSText.paste(_:)), keyEquivalent: "v")
        NSMenuItem("Select All", selector: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
      }
      NSMenuItem.windowMenu()
    }
  }
}
