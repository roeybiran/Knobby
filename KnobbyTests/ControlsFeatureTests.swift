import ComposableArchitecture
import Core
import CoreGraphics
import Foundation
import RBKit
import Synchronization
import Testing

@testable import Knobby

@MainActor
@Suite("ControlsFeature")
struct ControlsFeatureTests {

  @Test("appLaunched starts hotKeyManager and Core stream, toggles visibility, and stops on terminate")
  func lifecycleAndMonitoring() async {
    let (pressStream, pressContinuation) = AsyncStream<EventType>.makeStream()
    let (snapshotStream, snapshotContinuation) = AsyncStream<ControlsSnapshot>.makeStream()
    let started = Mutex(false)
    let stopped = Mutex(false)
    let monitoringEvents = Mutex<[Bool]>([])
    let refreshCount = Mutex(0)

    let speaker = DeviceControl(kind: .audioOutput(1), deviceName: "Speakers", currentValue: 0.5)

    let store = TestStore(initialState: ControlsFeature.State()) {
      ControlsFeature()
    } withDependencies: {
      $0.controlsServiceClient.start = { snapshotStream }
      $0.controlsServiceClient.setActiveMonitoring = { active in
        monitoringEvents.withLock { $0.append(active) }
      }
      $0.controlsServiceClient.refresh = {
        refreshCount.withLock { $0 += 1 }
      }
      $0.hotKeyManagerClient.start = { started.withLock { $0 = true } }
      $0.hotKeyManagerClient.stop = { stopped.withLock { $0 = true } }
      $0.hotKeyManagerClient.presses = { _ in pressStream }
      $0.preferredScreenClient.preferredScreen = { nil }
    }

    await store.send(.appLaunched)
    #expect(started.withLock { $0 })

    snapshotContinuation.yield(ControlsSnapshot(controls: [speaker]))
    await store.receive(\.snapshotUpdated) {
      $0.controls = [speaker]
      $0.focusedKind = speaker.id
    }

    pressContinuation.yield(.keyDown)
    await store.receive(\.toggleRequested)
    await store.receive(\.showRequested) {
      $0.isVisible = true
    }

    pressContinuation.yield(.keyDown)
    await store.receive(\.toggleRequested)
    await store.receive(\.dismissRequested) {
      $0.isVisible = false
    }

    await store.send(.appWillTerminate)
    await store.finish()

    #expect(stopped.withLock { $0 })
    #expect(monitoringEvents.withLock { $0 } == [true, false])
    #expect(refreshCount.withLock { $0 } == 1)
  }

  @Test("Keyboard and slider adjustments clamp values, track focus, unmute on nonzero volume, and send Core commands")
  func adjustmentsAndMute() async {
    let commands = Mutex<[ControlsCommand]>([])

    let speaker = DeviceControl(kind: .audioOutput(1), deviceName: "Speakers", currentValue: 0.95, isMuted: true)
    let display = DeviceControl(kind: .display(10), deviceName: "Display", currentValue: 0.05)

    let store = TestStore(
      initialState: ControlsFeature.State(controls: [speaker, display], focusedKind: speaker.id)
    ) {
      ControlsFeature()
    } withDependencies: {
      $0.controlsServiceClient.performCommand = { command in
        commands.withLock { $0.append(command) }
      }
    }

    await store.send(.increaseKeyPressed) {
      $0.controls[id: speaker.id]?.currentValue = 1
      $0.controls[id: speaker.id]?.isMuted = false
    }

    await store.send(.muteKeyPressed) {
      $0.controls[id: speaker.id]?.isMuted = true
    }

    await store.send(.minimizeKeyPressed) {
      $0.controls[id: speaker.id]?.currentValue = 0
    }

    await store.send(.focusChanged(display.id)) {
      $0.focusedKind = display.id
    }

    await store.send(.decreaseKeyPressed) {
      $0.controls[id: display.id]?.currentValue = 0
    }

    await store.send(.maximizeKeyPressed) {
      $0.controls[id: display.id]?.currentValue = 1
    }

    await store.send(.sliderChanged(display.id, 2.5))

    await store.send(.sliderChanged(display.id, -0.5)) {
      $0.controls[id: display.id]?.currentValue = 0
    }

    #expect(commands.withLock { $0 } == [
      .setVolume(1, 1),
      .setMuted(1, true),
      .setVolume(1, 0),
      .setBrightness(10, 0),
      .setBrightness(10, 1),
      .setBrightness(10, 1),
      .setBrightness(10, 0),
    ])
  }

  @Test("ControlsViewController updates slider floatValue when store state changes from empty")
  func viewControllerUpdatesSliderOnStoreMutation() async throws {
    let speaker = DeviceControl(kind: .audioOutput(1), deviceName: "Speakers", currentValue: 0.4)
    let display = DeviceControl(kind: .display(10), deviceName: "Display", currentValue: 0.6)
    let store = Store(initialState: ControlsFeature.State()) {
      ControlsFeature()
    } withDependencies: {
      $0.controlsServiceClient.performCommand = { _ in }
    }

    let vc = ControlsViewController(store: store)
    vc.loadViewIfNeeded()

    #expect(vc.firstSlider == nil)

    store.send(.snapshotUpdated(ControlsSnapshot(controls: [speaker, display])))
    try await Task.sleep(for: .milliseconds(50))

    #expect(vc.firstSlider?.floatValue == 0.4)

    store.send(.increaseKeyPressed)
    try await Task.sleep(for: .milliseconds(50))
    #expect(vc.firstSlider?.floatValue == 0.5)

    store.send(.increaseKeyPressed)
    try await Task.sleep(for: .milliseconds(50))
    #expect(vc.firstSlider?.floatValue == 0.6)

    let slider = try #require(vc.firstSlider)
    slider.floatValue = 0.85
    slider.sendAction(slider.action, to: slider.target)
    try await Task.sleep(for: .milliseconds(50))
    #expect(store.controls[id: speaker.id]?.currentValue == 0.85)
    #expect(slider.floatValue == 0.85)
  }

  @Test("DeviceControl symbols, formatted values, and accessibility descriptions")
  func controlPresentation() {
    let low = DeviceControl(kind: .audioOutput(1), deviceName: "Speakers", currentValue: 0.2, isMuted: false)
    let mid = DeviceControl(kind: .audioOutput(1), deviceName: "Speakers", currentValue: 0.5, isMuted: false)
    let high = DeviceControl(kind: .audioOutput(1), deviceName: "Speakers", currentValue: 0.85, isMuted: false)
    let muted = DeviceControl(kind: .audioOutput(1), deviceName: "Speakers", currentValue: 0.5, isMuted: true)
    let dimDisplay = DeviceControl(kind: .display(1), deviceName: "Display", currentValue: 0.3)
    let brightDisplay = DeviceControl(kind: .display(1), deviceName: "Display", currentValue: 0.75)

    #expect(low.imageName == "speaker.wave.1.fill")
    #expect(mid.imageName == "speaker.wave.2.fill")
    #expect(high.imageName == "speaker.wave.3.fill")
    #expect(high.formattedValue == "85%")
    #expect(mid.imageAccessibilityDescription == "Volume")

    #expect(muted.imageName == "speaker.slash.fill")
    #expect(muted.formattedValue == "Muted")
    #expect(muted.imageAccessibilityDescription == "Muted volume")

    #expect(dimDisplay.imageName == "sun.min.fill")
    #expect(brightDisplay.imageName == "sun.max.fill")
    #expect(brightDisplay.formattedValue == "75%")
    #expect(brightDisplay.imageAccessibilityDescription == "Brightness")
  }

}
