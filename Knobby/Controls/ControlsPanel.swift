import AppKit

final class ControlsPanel: NSPanel {
  override var canBecomeKey: Bool {
    true
  }

  override var canBecomeMain: Bool {
    true
  }

  static func makeMain() -> ControlsPanel {
    let panel = ControlsPanel()
    panel.hidesOnDeactivate = false
    panel.identifier = .mainWindow
    panel.level = .screenSaver
    panel.title = .APP_NAME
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
