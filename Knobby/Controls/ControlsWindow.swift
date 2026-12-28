import AppKit
import ComposableArchitecture

final class ControlsWindow: NSPanel {

  // MARK: Lifecycle

  init(store: StoreOf<ControlsFeature>) {
    self.store = store
    controlsView = ControlsView(store: store)
    super.init(
      contentRect: .zero,
      styleMask: [.utilityWindow, .nonactivatingPanel, .closable, .fullSizeContentView],
      backing: .buffered,
      defer: false,
    )

    hidesOnDeactivate = false
    identifier = .mainWindow
    level = .screenSaver
    title = .APP_NAME
    hasShadow = false
    backgroundColor = .clear
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    standardWindowButton(.closeButton)?.isHidden = true
    standardWindowButton(.miniaturizeButton)?.isHidden = true
    standardWindowButton(.zoomButton)?.isHidden = true
    collectionBehavior = [.moveToActiveSpace]
    becomesKeyOnlyIfNeeded = false
    #if DEBUG
    isMovable = true
    isMovableByWindowBackground = true
    #endif

    controlsView.wantsLayer = true
    controlsView.onContentSizeChange = { [weak self] in
      self?.updatePanelFrameIfVisible()
    }
    contentView = controlsView

    observeToken = observe { [weak self] in
      guard let self else { return }
      let visible = self.store.isVisible
      guard visible != lastRenderedVisibility else { return }
      lastRenderedVisibility = visible
      if visible {
        performShow()
      } else {
        performDismiss()
      }
    }
  }

  isolated deinit {
    observeToken = nil
  }

  // MARK: Internal

  override var canBecomeKey: Bool {
    true
  }

  override var canBecomeMain: Bool {
    true
  }

  override func resignKey() {
    super.resignKey()
    store.send(.windowResignedKey)
  }

  // MARK: Private

  private let store: StoreOf<ControlsFeature>
  private let controlsView: ControlsView
  private var observeToken: ObserveToken?
  private var lastRenderedVisibility = false
  private var transitionID = 0
  private var activeScreenFrame: CGRect?

  private func panelFrame(for screenFrame: CGRect) -> CGRect {
    let size = controlsView.preferredPanelSize
    return CGRect(
      x: round(screenFrame.midX - size.width / 2),
      y: screenFrame.maxY - size.height,
      width: size.width,
      height: size.height,
    )
  }

  private func updatePanelFrameIfVisible() {
    guard store.isVisible, let screenFrame = activeScreenFrame else { return }
    let nextFrame = panelFrame(for: screenFrame)
    if frame != nextFrame {
      setFrame(nextFrame, display: false, animate: false)
    }
    if let targetLayer = controlsView.layer {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      targetLayer.anchorPoint = CGPoint(x: 0.5, y: 1)
      targetLayer.position = CGPoint(x: controlsView.bounds.midX, y: controlsView.bounds.maxY)
      CATransaction.commit()
    }
  }

  private func performShow() {
    let preferredFrame = store.targetScreenFrame
    let targetScreen = preferredFrame.flatMap { frame in
      NSScreen.screens.first { $0.frame == frame }
    } ?? NSScreen.main
    guard let screenFrame = preferredFrame ?? targetScreen?.frame else { return }

    activeScreenFrame = screenFrame
    transitionID += 1
    let currentTransitionID = transitionID

    controlsView.updateTopInset(for: targetScreen)
    let nextFrame = panelFrame(for: screenFrame)
    if frame != nextFrame {
      setFrame(nextFrame, display: false, animate: false)
    }

    let targetLayer = controlsView.layer
    let isInterrupting = targetLayer?.animation(forKey: .PANEL_TRANSFORM_ANIMATION_KEY) != nil
      || targetLayer?.animation(forKey: .PANEL_OPACITY_ANIMATION_KEY) != nil
    let fromScale: CGFloat = isInterrupting
      ? ((targetLayer?.presentation()?.value(forKeyPath: "transform.scale.x") as? CGFloat) ?? 0.001)
      : 0.001
    let fromOpacity: Float = isInterrupting
      ? (targetLayer?.presentation()?.opacity ?? 0)
      : 0

    if let targetLayer {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      targetLayer.anchorPoint = CGPoint(x: 0.5, y: 1)
      targetLayer.position = CGPoint(x: controlsView.bounds.midX, y: controlsView.bounds.maxY)
      targetLayer.transform = CATransform3DIdentity
      targetLayer.opacity = 1
      CATransaction.commit()
    }

    makeKeyAndOrderFront(nil)
    makeFirstResponder(nil)

    if let targetLayer {
      let scaleAnimation = CASpringAnimation(perceptualDuration: .PANEL_SHOW_DURATION, bounce: .PANEL_SHOW_BOUNCE)
      scaleAnimation.keyPath = "transform.scale"
      scaleAnimation.fromValue = fromScale
      scaleAnimation.toValue = CGFloat(1)
      targetLayer.add(scaleAnimation, forKey: .PANEL_TRANSFORM_ANIMATION_KEY)

      let opacityAnimation = CABasicAnimation(keyPath: "opacity")
      opacityAnimation.fromValue = fromOpacity
      opacityAnimation.toValue = Float(1)
      opacityAnimation.duration = .PANEL_SHOW_OPACITY_DURATION
      opacityAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)
      targetLayer.add(opacityAnimation, forKey: .PANEL_OPACITY_ANIMATION_KEY)
    }

    controlsView.animateControlsIn { [weak self] in
      guard
        let self,
        transitionID == currentTransitionID,
        store.isVisible,
        !(firstResponder is NSSlider),
        let slider = controlsView.firstSlider
      else { return }

      makeFirstResponder(slider)
    }
  }

  private func performDismiss() {
    transitionID += 1
    let currentTransitionID = transitionID
    makeFirstResponder(nil)

    if let targetLayer = controlsView.layer {
      let fromScale = (targetLayer.presentation()?.value(forKeyPath: "transform.scale.x") as? CGFloat) ?? 1
      let fromOpacity = targetLayer.presentation()?.opacity ?? targetLayer.opacity

      CATransaction.begin()
      CATransaction.setDisableActions(true)
      targetLayer.anchorPoint = CGPoint(x: 0.5, y: 1)
      targetLayer.position = CGPoint(x: controlsView.bounds.midX, y: controlsView.bounds.maxY)
      targetLayer.transform = CATransform3DMakeScale(0.001, 0.001, 1)
      targetLayer.opacity = 0
      CATransaction.commit()

      let scaleAnimation = CASpringAnimation(perceptualDuration: .PANEL_HIDE_DURATION, bounce: 0)
      scaleAnimation.keyPath = "transform.scale"
      scaleAnimation.fromValue = fromScale
      scaleAnimation.toValue = CGFloat(0.001)
      targetLayer.add(scaleAnimation, forKey: .PANEL_TRANSFORM_ANIMATION_KEY)

      CATransaction.begin()
      CATransaction.setCompletionBlock { [weak self] in
        Task { @MainActor in
          guard let self, self.transitionID == currentTransitionID, !self.store.isVisible else { return }
          self.orderOut(nil)
          if let layer = self.controlsView.layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.removeAnimation(forKey: .PANEL_TRANSFORM_ANIMATION_KEY)
            layer.removeAnimation(forKey: .PANEL_OPACITY_ANIMATION_KEY)
            layer.transform = CATransform3DIdentity
            layer.opacity = 1
            CATransaction.commit()
          }
          self.controlsView.resetControlsAnimation()
          let hasOtherVisibleWindow = NSApplication.shared.windows.contains {
            $0 !== self && $0.isVisible && $0.canBecomeKey
          }
          if NSApplication.shared.keyWindow == nil, !hasOtherVisibleWindow {
            NSApplication.shared.deactivate()
          }
        }
      }

      let opacityAnimation = CAKeyframeAnimation(keyPath: "opacity")
      opacityAnimation.values = [fromOpacity, fromOpacity, Float(0)]
      opacityAnimation.keyTimes = [0, 0.72, 1]
      opacityAnimation.duration = .PANEL_HIDE_DURATION
      opacityAnimation.timingFunctions = [
        CAMediaTimingFunction(name: .linear),
        CAMediaTimingFunction(name: .easeIn),
      ]
      targetLayer.add(opacityAnimation, forKey: .PANEL_OPACITY_ANIMATION_KEY)

      CATransaction.commit()
    }

    controlsView.animateControlsOut()
  }

}
