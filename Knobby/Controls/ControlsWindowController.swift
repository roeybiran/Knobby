import AppKit
import ComposableArchitecture
import RBKit

// MARK: - ControlsWindowController

final class ControlsWindowController: NSObject {

  // MARK: Lifecycle

  init(store: StoreOf<ControlsFeature>) {
    self.store = store
    self.panel = ControlsPanel.makeMain()
    super.init()

    let viewController = ControlsViewController(store: store)
    panel.contentViewController = viewController
    panel.contentView?.wantsLayer = true
    panel.delegate = self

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

  // MARK: Private

  private let store: StoreOf<ControlsFeature>
  private let panel: ControlsPanel
  private var observeToken: ObserveToken?
  private var lastRenderedVisibility = false

  private var controlsViewController: ControlsViewController? {
    panel.contentViewController as? ControlsViewController
  }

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

    controlsViewController?.updateTopInset(for: targetScreen)
    panel.setFrame(frame, display: true, animate: false)
    panel.alphaValue = 0
    panel.makeKeyAndOrderFront(nil)
    panel.makeFirstResponder(nil)

    if let targetView = panel.contentView, let targetLayer = targetView.layer {
      targetLayer.anchorPoint = CGPoint(x: 0.5, y: 1)
      targetLayer.position = CGPoint(x: targetView.frame.midX, y: targetView.frame.maxY)
      targetLayer.add(showScaleAnimation, forKey: .PANEL_TRANSFORM_ANIMATION_KEY)
    }
    controlsViewController?.animateControlsIn()
    NSAnimationContext.runAnimationGroup { context in
      context.duration = .PANEL_SHOW_DURATION
      panel.animator().alphaValue = 1
    } completionHandler: { [weak self] in
      Task { @MainActor in
        guard
          let self,
          self.store.isVisible,
          !(self.panel.firstResponder is NSSlider),
          let slider = self.controlsViewController?.firstSlider
        else { return }

        self.panel.makeFirstResponder(slider)
      }
    }
  }

  private func performDismiss() {
    panel.makeFirstResponder(nil)

    if let targetView = panel.contentView, let targetLayer = targetView.layer {
      targetLayer.anchorPoint = CGPoint(x: 0.5, y: 1)
      targetLayer.position = CGPoint(x: targetView.frame.midX, y: targetView.frame.maxY)
      targetLayer.add(hideScaleAnimation, forKey: .PANEL_TRANSFORM_ANIMATION_KEY)
    }
    controlsViewController?.animateControlsOut()
    NSAnimationContext.runAnimationGroup { context in
      context.duration = .PANEL_HIDE_DURATION
      panel.animator().alphaValue = 0
    } completionHandler: { [weak self] in
      Task { @MainActor in
        // Knobby may have been shown again while the hide animation was running.
        guard let self, !self.store.isVisible else { return }
        self.panel.orderOut(nil)
        self.panel.contentView?.layer?.removeAnimation(forKey: .PANEL_TRANSFORM_ANIMATION_KEY)
        self.controlsViewController?.resetControlsAnimation()
        self.panel.alphaValue = 1
        let hasOtherVisibleWindow = NSApplication.shared.windows.contains {
          $0 !== self.panel && $0.isVisible && $0.canBecomeKey
        }
        if NSApplication.shared.keyWindow == nil, !hasOtherVisibleWindow {
          NSApplication.shared.deactivate()
        }
      }
    }
  }

}

// MARK: NSWindowDelegate

extension ControlsWindowController: NSWindowDelegate {
  func windowDidResignKey(_: Notification) {
    store.send(.windowResignedKey)
  }
}
