import AppKit
import RBKit

// MARK: - HUDWindowController

final class HUDWindowController: NSObject {

  // MARK: Lifecycle

  init(model: Model) {
    self.model = model
    self.panel = HUDPanel.makeMain()
    super.init()

    let viewController = HUDViewController(model: model) { [weak self] in
      self?.dismiss()
    }
    panel.contentViewController = viewController
    panel.contentView?.wantsLayer = true
    panel.delegate = self
  }

  // MARK: Internal

  func toggle() {
    if isVisible {
      dismiss()
    } else {
      show()
    }
  }

  func show() {
    let preferredFrame = RBAgentWindowManagerClient.liveValue.getPreferredScreen()?.frame
    let targetScreen = preferredFrame.flatMap { frame in
      NSScreen.screens.first { $0.frame == frame }
    } ?? NSScreen.main
    guard let frame = preferredFrame ?? targetScreen?.frame else {
      return
    }

    isVisible = true
    model.refresh()
    startRefreshing()
    hudViewController?.updateTopInset(for: targetScreen)
    panel.setFrame(frame, display: true, animate: false)
    panel.alphaValue = 0
    panel.makeKeyAndOrderFront(nil)
    panel.makeFirstResponder(nil)

    if let targetView = panel.contentView, let targetLayer = targetView.layer {
      targetLayer.anchorPoint = .init(x: 0.5, y: 1)
      targetLayer.position = .init(x: targetView.frame.midX, y: targetView.frame.maxY)
      targetLayer.add(showScaleAnimation, forKey: "transformAnim")
    }
    hudViewController?.animateControlsIn()
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.3
      panel.animator().alphaValue = 1
    } completionHandler: { [weak self] in
      Task { @MainActor in
        guard
          let self,
          self.isVisible,
          let slider = self.hudViewController?.firstSlider
        else { return }

        self.panel.makeFirstResponder(slider)
      }
    }
  }

  func dismiss() {
    guard isVisible else { return }
    isVisible = false
    refreshTimer?.invalidate()
    refreshTimer = nil
    panel.makeFirstResponder(nil)

    if let targetView = panel.contentView, let targetLayer = targetView.layer {
      targetLayer.anchorPoint = .init(x: 0.5, y: 1)
      targetLayer.position = .init(x: targetView.frame.midX, y: targetView.frame.maxY)
      targetLayer.add(hideScaleAnimation, forKey: "transformAnim")
    }
    hudViewController?.animateControlsOut()
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.25
      panel.animator().alphaValue = 0
    } completionHandler: { [weak self] in
      Task { @MainActor in
        // Knobby may have been shown again while the hide animation was running.
        guard let self, !self.isVisible else { return }
        self.panel.orderOut(nil)
        self.panel.contentView?.layer?.removeAnimation(forKey: "transformAnim")
        self.hudViewController?.resetControlsAnimation()
        self.panel.alphaValue = 1
        NSApplication.shared.deactivate()
      }
    }
  }

  // MARK: Private

  private let model: Model
  private let panel: HUDPanel
  private var isVisible = false
  private var refreshTimer: Timer?

  private var hudViewController: HUDViewController? {
    panel.contentViewController as? HUDViewController
  }

  private let showScaleAnimation: CASpringAnimation = {
    let animation = CASpringAnimation(perceptualDuration: 0.3, bounce: 0.3)
    animation.keyPath = "transform.scale"
    animation.fromValue = 0.001
    animation.toValue = 1.0
    return animation
  }()

  private let hideScaleAnimation: CASpringAnimation = {
    let animation = CASpringAnimation(perceptualDuration: 0.25, bounce: 0)
    animation.keyPath = "transform.scale"
    animation.fromValue = 1.0
    animation.toValue = 0.001
    animation.fillMode = .forwards
    animation.isRemovedOnCompletion = false
    return animation
  }()

  /// Volume, mute and brightness can change outside Knobby (media keys, Control Center),
  /// and brightness has no public change notification, so poll while Knobby is on screen.
  private func startRefreshing() {
    refreshTimer?.invalidate()
    let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
      Task { @MainActor in
        // Don't fight a slider that is being dragged.
        guard let self, self.isVisible, NSEvent.pressedMouseButtons == 0 else { return }
        self.model.refresh()
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    refreshTimer = timer
  }

}

// MARK: NSWindowDelegate

extension HUDWindowController: NSWindowDelegate {
  func windowDidBecomeKey(_: Notification) {
    isVisible = true
    if refreshTimer == nil {
      model.refresh()
      startRefreshing()
    }
  }

  func windowDidResignKey(_: Notification) {
    dismiss()
  }
}
