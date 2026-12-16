import AppKit

final class HUDPanel: NSPanel {
  override var canBecomeKey: Bool {
    true
  }

  override var canBecomeMain: Bool {
    true
  }

  static func makeMain() -> HUDPanel {
    let panel = HUDPanel()
    panel.hidesOnDeactivate = false
    panel.identifier = .mainWindow
    panel.level = .screenSaver
    panel.title = appName
    panel.styleMask = [.utilityWindow, .nonactivatingPanel, .closable, .fullSizeContentView]
    panel.hasShadow = false
    panel.backgroundColor = .clear
    panel.titlebarAppearsTransparent = true
    panel.titleVisibility = .hidden
    panel.standardWindowButton(.closeButton)?.isHidden = true
    panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
    panel.standardWindowButton(.zoomButton)?.isHidden = true
    panel.collectionBehavior = [.moveToActiveSpace]
    panel.becomesKeyOnlyIfNeeded = false
    #if DEBUG
    panel.isMovable = true
    panel.isMovableByWindowBackground = true
    #endif
    return panel
  }
}
