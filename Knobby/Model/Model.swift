import Foundation
import Observation

@MainActor
@Observable
final class Model {

  // MARK: Lifecycle

  init(
    audioToolboxClient: AudioToolboxClient = .liveValue,
    brightnessClient: BrightnessClient = .liveValue,
  ) {
    self.audioToolboxClient = audioToolboxClient
    self.brightnessClient = brightnessClient
    let displays = brightnessClient.displays()
    controls = Self.makeControls(
      audioToolboxClient: audioToolboxClient,
      brightnessClient: brightnessClient,
      displays: displays,
    )
    stopObservingOutputDevices = audioToolboxClient.observeOutputDevices { [weak self] in
      Task { @MainActor in
        self?.refresh()
      }
    }
    stopObservingDisplays = brightnessClient.observeDisplays { [weak self] in
      Task { @MainActor in
        self?.refresh()
      }
    }
  }

  isolated deinit {
    refreshTask?.cancel()
    stopObservingOutputDevices()
    stopObservingDisplays()
  }

  // MARK: Internal

  private(set) var controls: [DeviceControl]

  func increase(_ kind: DeviceControl.Kind) {
    guard let index = controls.firstIndex(where: { $0.id == kind }) else { return }
    applyValue(controls[index].currentValue + 0.1, at: index)
  }

  func maximize(_ kind: DeviceControl.Kind) {
    guard let index = controls.firstIndex(where: { $0.id == kind }) else { return }
    applyValue(1, at: index)
  }

  func minimize(_ kind: DeviceControl.Kind) {
    guard let index = controls.firstIndex(where: { $0.id == kind }) else { return }
    applyValue(.zero, at: index)
  }

  func decrease(_ kind: DeviceControl.Kind) {
    guard let index = controls.firstIndex(where: { $0.id == kind }) else { return }
    applyValue(controls[index].currentValue - 0.1, at: index)
  }

  func setValue(kind: DeviceControl.Kind, value: Float) {
    guard let index = controls.firstIndex(where: { $0.id == kind }) else { return }
    applyValue(value, at: index)
  }

  func toggleMute(_ kind: DeviceControl.Kind) {
    guard
      case .audioOutput(let deviceID) = kind,
      let index = controls.firstIndex(where: { $0.id == kind })
    else { return }
    let nextMuted = !controls[index].isMuted
    controls[index].isMuted = nextMuted
    audioToolboxClient.setMuted(deviceID, nextMuted)
  }

  func refresh() {
    refreshTask?.cancel()
    let displays = brightnessClient.displays()
    let audioClient = audioToolboxClient
    let brightnessClient = brightnessClient

    refreshTask = Task { [weak self] in
      let newControls = await Self.fetchControls(
        audioToolboxClient: audioClient,
        brightnessClient: brightnessClient,
        displays: displays,
      )
      guard !Task.isCancelled, let self else { return }
      guard newControls != self.controls else { return }
      self.controls = newControls
    }
  }

  func refreshNow() async {
    refresh()
    await refreshTask?.value
  }

  // MARK: Private

  private let audioToolboxClient: AudioToolboxClient
  private let brightnessClient: BrightnessClient
  private var stopObservingOutputDevices: @MainActor () -> Void = {}
  private var stopObservingDisplays: @MainActor () -> Void = {}
  private var refreshTask: Task<Void, Never>?

  @concurrent
  private static func fetchControls(
    audioToolboxClient: AudioToolboxClient,
    brightnessClient: BrightnessClient,
    displays: [BrightnessClient.Display],
  ) async -> [DeviceControl] {
    makeControls(
      audioToolboxClient: audioToolboxClient,
      brightnessClient: brightnessClient,
      displays: displays,
    )
  }

  private nonisolated static func makeControls(
    audioToolboxClient: AudioToolboxClient,
    brightnessClient: BrightnessClient,
    displays: [BrightnessClient.Display],
  ) -> [DeviceControl] {
    let audioControls = audioToolboxClient.outputDevices().map { device in
      DeviceControl(
        kind: .audioOutput(device.id),
        deviceName: device.name,
        currentValue: audioToolboxClient.getVolume(device.id),
        isMuted: audioToolboxClient.isMuted(device.id),
      )
    }
    let displayControls = displays.compactMap { display -> DeviceControl? in
      guard let brightness = brightnessClient.getBrightness(display.id) else { return nil }
      return DeviceControl(
        kind: .display(display.id),
        deviceName: display.name,
        currentValue: brightness,
      )
    }
    return audioControls + displayControls
  }

  private func applyValue(_ value: Float, at index: Int) {
    let clampedValue = max(0, min(1, value))
    controls[index].currentValue = clampedValue

    switch controls[index].kind {
    case .audioOutput(let deviceID):
      audioToolboxClient.setVolume(deviceID, clampedValue)
      // Setting a nonzero volume unmutes the device.
      if clampedValue > .zero {
        controls[index].isMuted = false
      }
    case .display(let displayID):
      brightnessClient.setBrightness(displayID, clampedValue)
    }
  }

}
