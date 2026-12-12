import Cocoa
import ComposableArchitecture
import KeyboardShortcuts
import SwiftUI

// MARK: - AppDelegate

final class AppDelegate: NSObject, NSApplicationDelegate {

  // MARK: Internal

  func applicationDidFinishLaunching(_: Notification) {
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.mainMenu = .mainMenu(settingsTarget: self)

    let hudView = KnobbyHUDView(
      store: hudStore,
      onToggle: { [weak self] in self?.toggleKnobby(nil) },
      onOpenSettings: { [weak self] in self?.orderFrontSettingsWindow(nil) },
      onQuit: { NSApplication.shared.terminate(nil) },
    )
    let hostingView = NSHostingView(rootView: hudView)
    hostingView.wantsLayer = true
    mainWindow.contentView = hostingView
    mainWindow.delegate = self
    mainWindow.onKeyAction = { [weak self] action in
      self?.handleKeyAction(action)
    }

    settingsStore.send(.syncedWithSystem(showsMenuBarExtra: statusItem.isVisible))
    let settingsView = NSHostingView(
      rootView: SettingsView(store: settingsStore, statusItem: statusItem, window: settingsWindow).fixedSize()
    )
    settingsWindow.contentView = settingsView

    KeyboardShortcuts.onKeyDown(for: .toggleKnobby) { [weak self] in
      self?.toggleKnobby(nil)
    }

    hudStore.send(.appeared)
  }

  func applicationSupportsSecureRestorableState(_: NSApplication) -> Bool {
    true
  }

  func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
    showKnobby()
    NSApplication.shared.activate()
    return false
  }

  @objc
  func toggleKnobby(_: Any?) {
    if hudStore.isVisible {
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
  private let hudStore = Store(initialState: KnobbyHUD.State()) {
    KnobbyHUD()
  }

  private let settingsStore = Store(initialState: Settings.State()) {
    Settings()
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

  private func handleKeyAction(_ action: HUDKeyAction) {
    switch action {
    case .decrease:
      hudStore.send(.decreaseKeyPressed)
    case .dismiss:
      dismissKnobby()
    case .focusNext:
      hudStore.send(.focusNextKeyPressed)
    case .focusPrevious:
      hudStore.send(.focusPreviousKeyPressed)
    case .increase:
      hudStore.send(.increaseKeyPressed)
    case .maximize:
      hudStore.send(.maximizeKeyPressed)
    case .minimize:
      hudStore.send(.minimizeKeyPressed)
    case .toggleMute:
      hudStore.send(.muteKeyPressed)
    }
  }

  private func showKnobby() {
    guard let frame = NSScreen.main?.frame else { return }

    hudStore.send(.showRequested)
    mainWindow.setFrame(frame, display: true, animate: false)
    mainWindow.alphaValue = 0
    mainWindow.makeKeyAndOrderFront(nil)

    if let targetView = mainWindow.contentView, let targetLayer = targetView.layer {
      targetLayer.anchorPoint = .init(x: 0.5, y: 1)
      targetLayer.position = .init(x: targetView.frame.midX, y: targetView.frame.maxY)
      targetLayer.add(showScaleAnimation, forKey: "transformAnim")
    }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.3
      mainWindow.animator().alphaValue = 1
    }
  }

  private func dismissKnobby() {
    guard hudStore.isVisible else { return }
    hudStore.send(.dismissRequested)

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
        guard let self, !self.hudStore.isVisible else { return }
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
    if !hudStore.isVisible {
      hudStore.send(.showRequested)
    }
  }

  func windowDidResignKey(_: Notification) {
    dismissKnobby()
  }
}
