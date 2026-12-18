import AppKit
import Foundation
import RBKit

let appName = "Knobby"

extension CGFloat {
  static let KNOBBY_WIDTH = Self(300)

  static let CONTROLS_CORNER_RADIUS = Self(24)
  static let CONTROLS_TOP_PADDING = Self(14)
  static let CONTROLS_BOTTOM_PADDING = Self(14)
  static let CONTROLS_HORIZONTAL_PADDING = Self(10)
  static let CONTROLS_COLUMN_SPACING = Self(10)
  static let CONTROLS_ROW_SPACING = Self(6)
  static let CONTROLS_DIVIDER_WIDTH = Self(1)
  static let CONTROLS_DIVIDER_BOTTOM_PADDING = Self(4)
  static let CONTROLS_HEADER_BOTTOM_PADDING = Self(2)
  static let CONTROLS_MENU_BUTTON_SIZE = Self(24)
  static let CONTROLS_MENU_BUTTON_TRAILING_PADDING = Self(8)
  static let CONTROLS_MENU_BUTTON_TOP_OFFSET = Self(7)
  static let CONTROLS_MENU_POPUP_OFFSET = Self(4)

  static let ROW_CORNER_RADIUS = Self(12)
  static let ROW_HORIZONTAL_PADDING = Self(10)
  static let ROW_VERTICAL_PADDING = Self(8)
  static let ROW_HEADER_SPACING = Self(8)
  static let ROW_CONTROLS_SPACING = Self(10)
  static let ROW_CONTENT_SPACING = Self(6)
  static let ROW_ICON_SIZE = Self(20)
}

extension NSColor {
  static let CONTROLS_BACKGROUND = NSColor.black
  static let CONTROLS_HEADER_TEXT = NSColor.tertiaryLabelColor
  static let CONTROLS_MENU_BUTTON_TINT = NSColor.secondaryLabelColor

  static let ROW_FOCUSED_BACKGROUND = NSColor.systemFill
  static let ROW_UNFOCUSED_BACKGROUND = NSColor.clear
  static let ROW_TITLE_FOCUSED = NSColor.labelColor
  static let ROW_TITLE_UNFOCUSED = NSColor.secondaryLabelColor
  static let ROW_VALUE_FOCUSED = NSColor.secondaryLabelColor
  static let ROW_VALUE_UNFOCUSED = NSColor.tertiaryLabelColor
  static let ROW_VALUE_MUTED = NSColor.tertiaryLabelColor
  static let ROW_ICON_FOCUSED = NSColor.labelColor
  static let ROW_ICON_UNFOCUSED = NSColor.secondaryLabelColor
  static let ROW_ICON_MUTED = NSColor.tertiaryLabelColor
  static let ROW_SLIDER_FILL_ACTIVE = NSColor.labelColor
  static let ROW_SLIDER_FILL_MUTED = NSColor.tertiaryLabelColor
}

extension NSUserInterfaceItemIdentifier {
  static let mainWindow = Self("MainWindow")
}

extension NSWindow.FrameAutosaveName {
  static let settingsWindow = Self("SettingsWindow")
}

extension HotKey.ID {
  static let toggleKnobby: Self = 1
}
