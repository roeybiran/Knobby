import Cocoa
import KeyboardShortcuts
import SwiftUI

// MARK: - AppDelegate

final class AppDelegate: NSObject, NSApplicationDelegate {

  // MARK: Internal

  func applicationDidFinishLaunching(_: Notification) {
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.mainMenu = .mainMenu(settingsTarget: self)

    mainWindow.contentViewController = ViewController(model: model) { [weak self] in
      self?.dismissKnobby()
    }
    mainWindow.contentView?.wantsLayer = true
    mainWindow.delegate = self

    let settingsView = NSHostingView(
      rootView: SettingsView(statusItem: statusItem, window: settingsWindow).fixedSize()
    )
    settingsWindow.contentView = settingsView

    KeyboardShortcuts.onKeyDown(for: .toggleKnobby) { [weak self] in
      self?.toggleKnobby(nil)
    }
  }

  func applicationSupportsSecureRestorableState(_: NSApplication) -> Bool {
    true
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows _: Bool) -> Bool {
    showKnobby()
    NSApplication.shared.activate()
    return false
  }

  @objc
  func toggleKnobby(_: Any?) {
    if isVisible {
      dismissKnobby()
    } else {
      showKnobby()
    }
  }

  @IBAction
  func orderFrontSettingsWindow(_ sender: Any?) {
    NSApplication.shared.activate()
    settingsWindow.makeKeyAndOrderFront(sender)
    settingsWindow.orderFrontRegardless()
  }

  // MARK: Private

  private let mainWindow = NSWindow.main
  private let settingsWindow = NSWindow.settings
  private let model = Model()
  private var isVisible = false
  private var refreshTimer: Timer?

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

  private let statusItem: NSStatusItem = {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.image = NSImage(named: "MenuBarExtra")
    item.button?.image?.isTemplate = true
    #if DEBUG
    item.button?.title = "DEV"
    #endif
    item.menu = .general()
    return item
  }()

  private func showKnobby() {
    guard let frame = NSScreen.main?.frame else { return }

    isVisible = true
    model.refresh()
    startRefreshing()
    mainWindow.setFrame(frame, display: true, animate: false)
    mainWindow.alphaValue = 0
    mainWindow.makeKeyAndOrderFront(nil)
    mainWindow.makeFirstResponder(nil)

    if let targetView = mainWindow.contentView, let targetLayer = targetView.layer {
      targetLayer.anchorPoint = .init(x: 0.5, y: 1)
      targetLayer.position = .init(x: targetView.frame.midX, y: targetView.frame.maxY)
      targetLayer.add(showScaleAnimation, forKey: "transformAnim")
    }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.3
      mainWindow.animator().alphaValue = 1
    } completionHandler: { [weak self] in
      Task { @MainActor in
        guard
          let self,
          self.isVisible,
          let viewController = self.mainWindow.contentViewController as? ViewController,
          let slider = viewController.firstSlider
        else { return }

        self.mainWindow.makeFirstResponder(slider)
      }
    }
  }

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

  private func dismissKnobby() {
    guard isVisible else { return }
    isVisible = false
    refreshTimer?.invalidate()
    refreshTimer = nil
    mainWindow.makeFirstResponder(nil)

    if let targetView = mainWindow.contentView, let targetLayer = targetView.layer {
      targetLayer.anchorPoint = .init(x: 0.5, y: 1)
      targetLayer.position = .init(x: targetView.frame.midX, y: targetView.frame.maxY)
      targetLayer.add(hideScaleAnimation, forKey: "transformAnim")
    }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.25
      mainWindow.animator().alphaValue = 0
    } completionHandler: { [weak self] in
      Task { @MainActor in
        // Knobby may have been shown again while the hide animation was running.
        guard let self, !self.isVisible else { return }
        self.mainWindow.orderOut(nil)
        self.mainWindow.contentView?.layer?.removeAnimation(forKey: "transformAnim")
        self.mainWindow.alphaValue = 1
        NSApplication.shared.deactivate()
      }
    }
  }

}

// MARK: NSWindowDelegate

extension AppDelegate: NSWindowDelegate {
  func windowDidBecomeKey(_: Notification) {
    isVisible = true
    if refreshTimer == nil {
      model.refresh()
      startRefreshing()
    }
  }

  func windowDidResignKey(_: Notification) {
    dismissKnobby()
  }
}
