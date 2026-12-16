import AppKit

final class ControlsContainerView: NSView {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    appearance = NSAppearance(named: .darkAqua)
    wantsLayer = true
    layer?.backgroundColor = NSColor.CONTROLS_BACKGROUND.cgColor
    layer?.cornerRadius = .CONTROLS_CORNER_RADIUS
    layer?.cornerCurve = .continuous
    layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    layer?.masksToBounds = true
  }

  required init?(coder _: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }
}
