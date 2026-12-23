import AppKit
import ComposableArchitecture

final class ControlsWindow: NSPanel {

  // MARK: Lifecycle

  init(store: StoreOf<ControlsFeature>) {
    self.store = store
    self.controlsView = ControlsView(store: store)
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
    contentView = controlsView

    observeToken = observe { [weak self] in
      guard let self else { return }
      let visible = self.store.isVisible
      guard visible != self.lastRenderedVisibility else { return }
      self.lastRenderedVisibility = visible
      if visible {
        self.performShow()
      } else {
        self.performDismiss()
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

  private let showScaleAnimation: CASpringAnimation = {
    let animation = CASpringAnimation(perceptualDuration: .PANEL_SHOW_DURATION, bounce: .PANEL_SHOW_BOUNCE)
    animation.keyPath = "transform.scale"
    animation.fromValue = 0.001
    animation.toValue = 1.0
    return animation
  }()

  private let hideScaleAnimation: CASpringAnimation = {
    let animation = CASpringAnimation(perceptualDuration: .PANEL_HIDE_DURATION, bounce: 0)
    animation.keyPath = "transform.scale"
    animation.fromValue = 1.0
    animation.toValue = 0.001
    animation.fillMode = .forwards
    animation.isRemovedOnCompletion = false
    return animation
  }()

  private func performShow() {
    let preferredFrame = store.targetScreenFrame
    let targetScreen = preferredFrame.flatMap { frame in
      NSScreen.screens.first { $0.frame == frame }
    } ?? NSScreen.main
    guard let frame = preferredFrame ?? targetScreen?.frame else { return }

    controlsView.updateTopInset(for: targetScreen)
    setFrame(frame, display: true, animate: false)
    alphaValue = 0
    makeKeyAndOrderFront(nil)
    makeFirstResponder(nil)

    if let targetLayer = controlsView.layer {
      targetLayer.anchorPoint = CGPoint(x: 0.5, y: 1)
      targetLayer.position = CGPoint(x: controlsView.frame.midX, y: controlsView.frame.maxY)
      targetLayer.add(showScaleAnimation, forKey: .PANEL_TRANSFORM_ANIMATION_KEY)
    }
    controlsView.animateControlsIn()
    NSAnimationContext.runAnimationGroup { context in
      context.duration = .PANEL_SHOW_DURATION
      animator().alphaValue = 1
    } completionHandler: { [weak self] in
      Task { @MainActor in
        guard
          let self,
          self.store.isVisible,
          !(self.firstResponder is NSSlider),
          let slider = self.controlsView.firstSlider
        else { return }

        self.makeFirstResponder(slider)
      }
    }
  }

  private func performDismiss() {
    makeFirstResponder(nil)

    if let targetLayer = controlsView.layer {
      targetLayer.anchorPoint = CGPoint(x: 0.5, y: 1)
      targetLayer.position = CGPoint(x: controlsView.frame.midX, y: controlsView.frame.maxY)
      targetLayer.add(hideScaleAnimation, forKey: .PANEL_TRANSFORM_ANIMATION_KEY)
    }
    controlsView.animateControlsOut()
    NSAnimationContext.runAnimationGroup { context in
      context.duration = .PANEL_HIDE_DURATION
      animator().alphaValue = 0
    } completionHandler: { [weak self] in
      Task { @MainActor in
        guard let self, !self.store.isVisible else { return }
        self.orderOut(nil)
        self.controlsView.layer?.removeAnimation(forKey: .PANEL_TRANSFORM_ANIMATION_KEY)
        self.controlsView.resetControlsAnimation()
        self.alphaValue = 1
        let hasOtherVisibleWindow = NSApplication.shared.windows.contains {
          $0 !== self && $0.isVisible && $0.canBecomeKey
        }
        if NSApplication.shared.keyWindow == nil, !hasOtherVisibleWindow {
          NSApplication.shared.deactivate()
        }
      }
    }
  }

}
