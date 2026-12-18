import AudioToolbox
import ComposableArchitecture
import CoreGraphics
import Foundation
import RBKit
import Synchronization
import Testing

@testable import Knobby

@MainActor
@Suite("ControlsFeature")
struct ControlsFeatureTests {

  @Test("appLaunched starts hotKeyManager, responds to keyDown presses, and stops on terminate")
  func hotKeyLifecycle() async {
    let (pressStream, pressContinuation) = AsyncStream<EventType>.makeStream()
    let started = Mutex(false)
    let stopped = Mutex(false)

    let store = TestStore(initialState: ControlsFeature.State()) {
      ControlsFeature()
    } withDependencies: {
      $0.audioObjectClient = .mock()
      $0.displayScreenClient.screens = { [] }
      $0.displayScreenClient.screenParameterChanges = { .never }
      $0.displayServicesClient.brightnessChanges = { _ in .never }
      $0.hotKeyManagerClient.start = { started.withLock { $0 = true } }
      $0.hotKeyManagerClient.stop = { stopped.withLock { $0 = true } }
      $0.hotKeyManagerClient.presses = { _ in pressStream }
      $0.rbAgentWindowManagerClient.getPreferredScreen = { nil }
    }

    await store.send(.appLaunched)
    #expect(started.withLock { $0 })
    await store.receive(\.controlsLoaded)

    pressContinuation.yield(.keyDown)
    await store.receive(\.toggleRequested)
    await store.receive(\.showRequested) {
      $0.isVisible = true
    }
    await store.receive(\.controlsLoaded)

    pressContinuation.yield(.keyDown)
    await store.receive(\.toggleRequested)
    await store.receive(\.dismissRequested) {
      $0.isVisible = false
    }

    await store.send(.appWillTerminate)
    await store.finish()
    #expect(stopped.withLock { $0 })
  }

  @Test("Keyboard and slider adjustments clamp values, track focus, unmute on nonzero volume, and toggle mute")
  func adjustmentsAndMute() async {
    let volumes = Mutex<[(AudioDeviceID, Float)]>([])
    let mutes = Mutex<[(AudioDeviceID, Bool)]>([])
    let brightnesses = Mutex<[(CGDirectDisplayID, Float)]>([])

    let speaker = DeviceControl(kind: .audioOutput(1), deviceName: "Speakers", currentValue: 0.95, isMuted: true)
    let display = DeviceControl(kind: .display(10), deviceName: "Display", currentValue: 0.05)

    let store = TestStore(
      initialState: ControlsFeature.State(controls: [speaker, display], focusedKind: speaker.id)
    ) {
      ControlsFeature()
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

    #expect(volumes.withLock { $0.map(\.1) } == [1, 0])
    #expect(mutes.withLock { $0.map(\.1) } == [false, true])
    #expect(brightnesses.withLock { $0.map(\.1) } == [0, 1, 1, 0])
  }

  @Test("showRequested subscribes to brightness push notifications and cancels on dismiss")
  func pushNotificationLifecycle() async {
    let brightness = Mutex<Float>(0.5)
    let (brightnessStream, brightnessContinuation) = AsyncStream<Void>.makeStream()

    let store = TestStore(initialState: ControlsFeature.State()) {
      ControlsFeature()
    } withDependencies: {
      $0.audioObjectClient = .mock()
      $0.continuousClock = ImmediateClock()
      $0.displayScreenClient.screens = { [ScreenClient.Screen(id: 10, name: "Display")] }
      $0.displayServicesClient.getBrightness = { _ in brightness.withLock { $0 } }
      $0.displayServicesClient.brightnessChanges = { ids in
        ids == [10] ? brightnessStream : .never
      }
      $0.rbAgentWindowManagerClient.getPreferredScreen = { nil }
    }

    await store.send(.showRequested) {
      $0.isVisible = true
    }
    await store.receive(\.controlsLoaded) {
      $0.controls = [
        DeviceControl(kind: .display(10), deviceName: "Display", currentValue: 0.5),
      ]
      $0.focusedKind = .display(10)
    }

    brightness.withLock { $0 = 0.75 }
    brightnessContinuation.yield()
    await store.receive(\.externalLevelChanged)
    await store.receive(\.refreshRequested)
    await store.receive(\.controlsLoaded) {
      $0.controls[id: .display(10)]?.currentValue = 0.75
    }

    await store.send(.dismissRequested) {
      $0.isVisible = false
    }
    await store.finish()
  }

  @Test("Coalesces echo notifications during rapid slider changes and deduplicates duplicate display IDs")
  func debouncesEchoesAndDeduplicatesScreens() async {
    let clock = TestClock()
    let brightness = Mutex<Float>(0.5)
    let (brightnessStream, brightnessContinuation) = AsyncStream<Void>.makeStream()

    let store = TestStore(initialState: ControlsFeature.State()) {
      ControlsFeature()
    } withDependencies: {
      $0.audioObjectClient = .mock()
      $0.continuousClock = clock
      $0.displayScreenClient.screens = {
        [
          ScreenClient.Screen(id: 10, name: "Display"),
          ScreenClient.Screen(id: 10, name: "Display Mirror"),
        ]
      }
      $0.displayServicesClient.getBrightness = { _ in brightness.withLock { $0 } }
      $0.displayServicesClient.setBrightness = { _, val in
        brightness.withLock { $0 = val }
      }
      $0.displayServicesClient.brightnessChanges = { ids in
        ids == [10] ? brightnessStream : .never
      }
      $0.rbAgentWindowManagerClient.getPreferredScreen = { nil }
    }

    await store.send(.showRequested) {
      $0.isVisible = true
    }
    await store.receive(\.controlsLoaded) {
      $0.controls = [
        DeviceControl(kind: .display(10), deviceName: "Display", currentValue: 0.5),
      ]
      $0.focusedKind = .display(10)
    }

    await store.send(.sliderChanged(.display(10), 0.6)) {
      $0.controls[id: .display(10)]?.currentValue = 0.6
    }
    brightnessContinuation.yield()
    await store.receive(\.externalLevelChanged)

    await clock.advance(by: .milliseconds(20))
    await store.send(.sliderChanged(.display(10), 0.8)) {
      $0.controls[id: .display(10)]?.currentValue = 0.8
    }
    brightnessContinuation.yield()
    await store.receive(\.externalLevelChanged)

    await clock.advance(by: .milliseconds(50))
    await store.receive(\.refreshRequested)
    await store.receive(\.controlsLoaded)

    await store.send(.dismissRequested) {
      $0.isVisible = false
    }
    await store.finish()
  }

  @Test("ControlsViewController updates slider floatValue when store state changes from empty")
  func viewControllerUpdatesSliderOnStoreMutation() async throws {
    let speaker = DeviceControl(kind: .audioOutput(1), deviceName: "Speakers", currentValue: 0.4)
    let display = DeviceControl(kind: .display(10), deviceName: "Display", currentValue: 0.6)
    let store = Store(initialState: ControlsFeature.State()) {
      ControlsFeature()
    } withDependencies: {
      $0.audioObjectClient = .mock()
      $0.displayServicesClient.setBrightness = { _, _ in }
    }

    let vc = ControlsViewController(store: store)
    vc.loadViewIfNeeded()

    #expect(vc.firstSlider == nil)

    store.send(.controlsLoaded([speaker, display]))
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
      volumeAndMuteChanges: { _ in .never },
    )
  }
}
