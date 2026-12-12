import AppKit
import Carbon

// MARK: - HUDKeyAction

enum HUDKeyAction {
  case decrease
  case dismiss
  case focusNext
  case focusPrevious
  case increase
  case maximize
  case minimize
  case toggleMute
}

// MARK: - HUDPanel

final class HUDPanel: NSPanel {
  var onKeyAction: ((HUDKeyAction) -> Void)?

  override var canBecomeKey: Bool {
    true
  }

  override var canBecomeMain: Bool {
    true
  }

  override func keyDown(with event: NSEvent) {
    let modifiers = event.modifierFlags.intersection([.command, .control, .option])
    guard modifiers.isEmpty else {
      super.keyDown(with: event)
      return
    }

    switch Int(event.keyCode) {
    case kVK_ANSI_H:
      onKeyAction?(.decrease)
    case kVK_ANSI_J:
      onKeyAction?(.minimize)
    case kVK_ANSI_K:
      onKeyAction?(.maximize)
    case kVK_ANSI_L:
      onKeyAction?(.increase)
    case kVK_ANSI_M:
      onKeyAction?(.toggleMute)
    case kVK_Tab:
      if event.modifierFlags.contains(.shift) {
        onKeyAction?(.focusPrevious)
      } else {
        onKeyAction?(.focusNext)
      }
    case kVK_Escape:
      onKeyAction?(.dismiss)
    default:
      super.keyDown(with: event)
    }
  }

  override func cancelOperation(_: Any?) {
    onKeyAction?(.dismiss)
  }
}

// MARK: - NSWindow

extension NSWindow {
  static let main: HUDPanel = {
    let panel = HUDPanel()
    panel.hidesOnDeactivate = false
    panel.identifier = .mainWindow
    panel.level = .screenSaver
    panel.title = appName
    panel.styleMask = [.utilityWindow, .nonactivatingPanel, .closable]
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
  }()
}
