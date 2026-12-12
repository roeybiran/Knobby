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
    values = Self.makeValues(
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

  private(set) var values: [AdjustableMetric]

  func increase(_ kind: AdjustableMetric.Kind) {
    guard let index = values.firstIndex(where: { $0.id == kind }) else { return }
    applyValue(values[index].currentValue + 0.1, at: index)
  }

  func maximize(_ kind: AdjustableMetric.Kind) {
    guard let index = values.firstIndex(where: { $0.id == kind }) else { return }
    applyValue(1, at: index)
  }

  func minimize(_ kind: AdjustableMetric.Kind) {
    guard let index = values.firstIndex(where: { $0.id == kind }) else { return }
    applyValue(.zero, at: index)
  }

  func decrease(_ kind: AdjustableMetric.Kind) {
    guard let index = values.firstIndex(where: { $0.id == kind }) else { return }
    applyValue(values[index].currentValue - 0.1, at: index)
  }

  func setValue(kind: AdjustableMetric.Kind, value: Float) {
    guard let index = values.firstIndex(where: { $0.id == kind }) else { return }
    applyValue(value, at: index)
  }

  func toggleMute(_ kind: AdjustableMetric.Kind) {
    guard
      case .outputDevice(let deviceID) = kind,
      let index = values.firstIndex(where: { $0.id == kind })
    else { return }
    let nextMuted = !values[index].isMuted
    values[index].isMuted = nextMuted
    audioToolboxClient.setMuted(deviceID, nextMuted)
  }

  func refresh() {
    refreshTask?.cancel()
    let displays = brightnessClient.displays()
    let audioClient = audioToolboxClient
    let brightnessClient = brightnessClient

    refreshTask = Task { [weak self] in
      let newValues = await Self.fetchValues(
        audioToolboxClient: audioClient,
        brightnessClient: brightnessClient,
        displays: displays,
      )
      guard !Task.isCancelled, let self else { return }
      guard newValues != self.values else { return }
      self.values = newValues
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
  private static func fetchValues(
    audioToolboxClient: AudioToolboxClient,
    brightnessClient: BrightnessClient,
    displays: [BrightnessClient.Display],
  ) async -> [AdjustableMetric] {
    makeValues(
      audioToolboxClient: audioToolboxClient,
      brightnessClient: brightnessClient,
      displays: displays,
    )
  }

  private nonisolated static func makeValues(
    audioToolboxClient: AudioToolboxClient,
    brightnessClient: BrightnessClient,
    displays: [BrightnessClient.Display],
  ) -> [AdjustableMetric] {
    let outputMetrics = audioToolboxClient.outputDevices().map { device in
      AdjustableMetric(
        kind: .outputDevice(device.id),
        deviceName: device.name,
        currentValue: audioToolboxClient.getVolume(device.id),
        isMuted: audioToolboxClient.isMuted(device.id),
      )
    }
    let displayMetrics = displays.compactMap { display -> AdjustableMetric? in
      guard let brightness = brightnessClient.getBrightness(display.id) else { return nil }
      return AdjustableMetric(
        kind: .displayDevice(display.id),
        deviceName: display.name,
        currentValue: brightness,
      )
    }
    return outputMetrics + displayMetrics
  }

  private func applyValue(_ value: Float, at index: Int) {
    let clampedValue = max(0, min(1, value))
    values[index].currentValue = clampedValue

    switch values[index].kind {
    case .outputDevice(let deviceID):
      audioToolboxClient.setVolume(deviceID, clampedValue)
      // Setting a nonzero volume unmutes the device.
      if clampedValue > .zero {
        values[index].isMuted = false
      }
    case .displayDevice(let displayID):
      brightnessClient.setBrightness(displayID, clampedValue)
    }
  }

}
