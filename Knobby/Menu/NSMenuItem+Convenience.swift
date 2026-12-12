import AppKit

extension NSMenuItem {
  convenience init(
    _ title: String,
    selector: Selector? = nil,
    target: AnyObject? = nil,
    keyEquivalent: String = "",
    modifierMask: NSEvent.ModifierFlags? = nil,
    @MenuBuilder builder: () -> [NSMenuItem] = { [] },
  ) {
    self.init(title: title, action: selector, keyEquivalent: keyEquivalent)
    self.target = target
    if let modifierMask {
      keyEquivalentModifierMask = modifierMask
    }
    let children = builder()
    guard !children.isEmpty else { return }
    let menu = NSMenu(title: title)
    menu.items = children
    submenu = menu
  }

  static func servicesMenu(app: NSApplication = .shared) -> NSMenuItem {
    let item = NSMenuItem("Services")
    let submenu = NSMenu(title: "Services")
    item.submenu = submenu
    app.servicesMenu = submenu
    return item
  }

  static func windowMenu(app: NSApplication = .shared) -> NSMenuItem {
    let item = NSMenuItem("Window") {
      NSMenuItem("Minimize", selector: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
      NSMenuItem("Zoom", selector: #selector(NSWindow.performZoom(_:)))
      NSMenuItem.separator()
      NSMenuItem("Bring All to Front", selector: #selector(NSApplication.arrangeInFront(_:)))
    }
    app.windowsMenu = item.submenu
    return item
  }
}
