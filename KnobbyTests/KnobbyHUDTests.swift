import AudioToolbox
import ComposableArchitecture
import CoreGraphics
import Foundation
import Synchronization
import Testing

@testable import Knobby

@MainActor
@Suite("KnobbyHUD")
struct KnobbyHUDTests {

  @Test("Focus navigation cycles forward and backward across all metrics")
  func focusNavigation() async {
    let speaker = AdjustableMetric(kind: .outputDevice(1), deviceName: "Speakers", currentValue: 0.5)
    let headphones = AdjustableMetric(kind: .outputDevice(2), deviceName: "Headphones", currentValue: 0.3)
    let display = AdjustableMetric(kind: .displayDevice(10), deviceName: "Display", currentValue: 0.8)

    let store = TestStore(
      initialState: KnobbyHUD.State(
        focusedKind: speaker.id,
        metrics: [speaker, headphones, display],
      )
    ) {
      KnobbyHUD()
    }

    await store.send(.focusNextKeyPressed) {
      $0.focusedKind = headphones.id
    }
    await store.send(.focusNextKeyPressed) {
      $0.focusedKind = display.id
    }
    await store.send(.focusNextKeyPressed) {
      $0.focusedKind = speaker.id
    }
    await store.send(.focusPreviousKeyPressed) {
      $0.focusedKind = display.id
    }
  }

  @Test("Keyboard adjustments clamp values, unmute on nonzero volume, and toggle mute")
  func keyboardAdjustmentsAndMute() async {
    let volumes = Mutex<[(AudioDeviceID, Float)]>([])
    let mutes = Mutex<[(AudioDeviceID, Bool)]>([])
    let brightnesses = Mutex<[(CGDirectDisplayID, Float)]>([])

    let speaker = AdjustableMetric(kind: .outputDevice(1), deviceName: "Speakers", currentValue: 0.95, isMuted: true)
    let display = AdjustableMetric(kind: .displayDevice(10), deviceName: "Display", currentValue: 0.05)

    let store = TestStore(
      initialState: KnobbyHUD.State(
        focusedKind: speaker.id,
        metrics: [speaker, display],
      )
    ) {
      KnobbyHUD()
    } withDependencies: {
      $0.audioObjectClient = .mock(
        onSetVolume: { id, vol in volumes.withLock { $0.append((id, vol)) } },
        onSetMuted: { id, muted in mutes.withLock { $0.append((id, muted)) } },
      )
      $0.displayServicesClient.setBrightness = { id, val in
        brightnesses.withLock { $0.append((id, val)) }
      }
    }

    await store.send(.increaseKeyPressed) {
      $0.metrics[id: speaker.id]?.currentValue = 1
      $0.metrics[id: speaker.id]?.isMuted = false
    }

    await store.send(.muteKeyPressed) {
      $0.metrics[id: speaker.id]?.isMuted = true
    }

    await store.send(.muteButtonTapped(speaker.id)) {
      $0.metrics[id: speaker.id]?.isMuted = false
    }

    await store.send(.minimizeKeyPressed) {
      $0.metrics[id: speaker.id]?.currentValue = 0
    }

    await store.send(.rowTapped(display.id)) {
      $0.focusedKind = display.id
    }

    await store.send(.decreaseKeyPressed) {
      $0.metrics[id: display.id]?.currentValue = 0
    }

    await store.send(.maximizeKeyPressed) {
      $0.metrics[id: display.id]?.currentValue = 1
    }

    #expect(volumes.withLock { $0.map(\.1) } == [1, 0])
    #expect(mutes.withLock { $0.map(\.1) } == [false, true, false])
    #expect(brightnesses.withLock { $0.map(\.1) } == [0, 1])
  }

  @Test("showRequested polls via continuousClock, pauses while dragging, and cancels on dismiss")
  func pollingLifecycle() async {
    let clock = TestClock()
    let brightness = Mutex<Float>(0.5)

    let store = TestStore(initialState: KnobbyHUD.State()) {
      KnobbyHUD()
    } withDependencies: {
      $0.continuousClock = clock
      $0.audioObjectClient = .mock()
      $0.screenClient.screens = { [.init(id: 10, name: "Display")] }
      $0.displayServicesClient.getBrightness = { _ in brightness.withLock { $0 } }
    }

    await store.send(.showRequested) {
      $0.isVisible = true
    }
    await store.receive(\.metricsLoaded) {
      $0.metrics = [
        AdjustableMetric(kind: .displayDevice(10), deviceName: "Display", currentValue: 0.5),
      ]
      $0.focusedKind = .displayDevice(10)
    }

    // External brightness change picked up on next 500ms tick.
    brightness.withLock { $0 = 0.75 }
    await clock.advance(by: .milliseconds(500))
    await store.receive(\.pollingTicked)
    await store.receive(\.metricsLoaded) {
      $0.metrics[id: .displayDevice(10)]?.currentValue = 0.75
    }

    // While dragging, polling ticks do not trigger a refresh.
    await store.send(.sliderDragChanged(true)) {
      $0.isDragging = true
    }
    brightness.withLock { $0 = 0.2 }
    await clock.advance(by: .milliseconds(500))
    await store.receive(\.pollingTicked)

    // Dismissing cancels the polling timer cleanly.
    await store.send(.dismissRequested) {
      $0.isVisible = false
      $0.isDragging = false
    }
  }

}

// MARK: - AudioObjectClient Mock Helper

private extension AudioObjectClient {
  static func mock(
    onSetVolume: @escaping @Sendable (AudioDeviceID, Float) -> Void = { _, _ in },
    onSetMuted: @escaping @Sendable (AudioDeviceID, Bool) -> Void = { _, _ in },
  ) -> Self {
    Self(
      hasProperty: { _, address in
        address.pointee.mSelector == kAudioDevicePropertyMute
      },
      isPropertySettable: { _, address, outSettable in
        if address.pointee.mSelector == kAudioDevicePropertyMute {
          outSettable.pointee = DarwinBoolean(true)
          return noErr
        }
        return kAudioHardwareUnspecifiedError
      },
      getPropertyDataSize: { _, _, outSize in
        outSize.pointee = 0
        return noErr
      },
      getPropertyData: { _, _, _, _ in noErr },
      setPropertyData: { deviceID, address, _, data in
        switch address.pointee.mSelector {
        case kAudioHardwareServiceDeviceProperty_VirtualMainVolume:
          onSetVolume(deviceID, data.assumingMemoryBound(to: Float32.self).pointee)
        case kAudioDevicePropertyMute:
          onSetMuted(deviceID, data.assumingMemoryBound(to: UInt32.self).pointee != 0)
        default:
          break
        }
        return noErr
      },
      outputDeviceChanges: { .never },
    )
  }
}
