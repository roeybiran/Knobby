import AppKit

final class HUDContainerView: NSView {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    appearance = NSAppearance(named: .darkAqua)
    wantsLayer = true
    layer?.backgroundColor = NSColor.HUD_BACKGROUND.cgColor
    layer?.cornerRadius = .HUD_CORNER_RADIUS
    layer?.cornerCurve = .continuous
    layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    layer?.masksToBounds = true
  }

  required init?(coder _: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }
}
