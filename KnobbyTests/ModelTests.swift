import AudioToolbox
import CoreGraphics
import Foundation
import Synchronization
import Testing

@testable import Knobby

@MainActor
@Suite("Model")
struct ModelTests {

  @Test("Initializes audio devices and filters unsupported displays")
  func initialValues() {
    let model = Model(
      audioToolboxClient: .init(
        outputDevices: { [.init(id: 1, name: "Speakers")] },
        getVolume: { _ in 0.4 },
        setVolume: { _, _ in },
        isMuted: { _ in true },
        setMuted: { _, _ in },
        observeOutputDevices: { _ in {} },
      ),
      brightnessClient: .init(
        displays: {
          [
            .init(id: 10, name: "Built-in Display"),
            .init(id: 20, name: "External HDMI"),
          ]
        },
        getBrightness: { $0 == 10 ? 0.75 : nil },
        setBrightness: { _, _ in },
        observeDisplays: { _ in {} },
      ),
    )

    #expect(model.values == [
      AdjustableMetric(kind: .outputDevice(1), deviceName: "Speakers", currentValue: 0.4, isMuted: true),
      AdjustableMetric(kind: .displayDevice(10), deviceName: "Built-in Display", currentValue: 0.75),
    ])
  }

  @Test("Clamps adjustments and unmutes audio when setting nonzero volume")
  func adjustmentsAndUnmuting() {
    let recordedVolumes = Mutex<[(AudioDeviceID, Float)]>([])
    let recordedBrightness = Mutex<[(CGDirectDisplayID, Float)]>([])

    let model = Model(
      audioToolboxClient: .init(
        outputDevices: { [.init(id: 1, name: "Speakers")] },
        getVolume: { _ in 0.95 },
        setVolume: { id, vol in recordedVolumes.withLock { $0.append((id, vol)) } },
        isMuted: { _ in true },
        setMuted: { _, _ in },
        observeOutputDevices: { _ in {} },
      ),
      brightnessClient: .init(
        displays: { [.init(id: 10, name: "Display")] },
        getBrightness: { _ in 0.05 },
        setBrightness: { id, val in recordedBrightness.withLock { $0.append((id, val)) } },
        observeDisplays: { _ in {} },
      ),
    )

    model.increase(.outputDevice(1))
    #expect(model.values[0].currentValue == 1)
    #expect(model.values[0].isMuted == false)

    model.minimize(.outputDevice(1))
    #expect(model.values[0].currentValue == 0)

    model.decrease(.displayDevice(10))
    #expect(model.values[1].currentValue == 0)

    model.maximize(.displayDevice(10))
    #expect(model.values[1].currentValue == 1)

    model.setValue(kind: .displayDevice(10), value: 2.5)
    #expect(model.values[1].currentValue == 1)

    model.setValue(kind: .displayDevice(10), value: -0.5)
    #expect(model.values[1].currentValue == 0)

    let volumes = recordedVolumes.withLock { $0 }
    #expect(volumes.count == 2)
    #expect(volumes[0].0 == 1 && volumes[0].1 == 1)
    #expect(volumes[1].0 == 1 && volumes[1].1 == 0)

    let brightnesses = recordedBrightness.withLock { $0 }
    #expect(brightnesses.count == 4)
    #expect(brightnesses.map { $0.1 } == [0, 1, 1, 0])
  }

  @Test("toggleMute toggles audio mute state without changing saved volume")
  func toggleMute() {
    let recordedMutes = Mutex<[(AudioDeviceID, Bool)]>([])

    let model = Model(
      audioToolboxClient: .init(
        outputDevices: { [.init(id: 1, name: "Speakers")] },
        getVolume: { _ in 0.6 },
        setVolume: { _, _ in },
        isMuted: { _ in false },
        setMuted: { id, muted in recordedMutes.withLock { $0.append((id, muted)) } },
        observeOutputDevices: { _ in {} },
      ),
      brightnessClient: .init(
        displays: { [.init(id: 10, name: "Display")] },
        getBrightness: { _ in 0.5 },
        setBrightness: { _, _ in },
        observeDisplays: { _ in {} },
      ),
    )

    model.toggleMute(.outputDevice(1))
    #expect(model.values[0].isMuted == true)
    #expect(model.values[0].currentValue == 0.6)

    model.toggleMute(.outputDevice(1))
    #expect(model.values[0].isMuted == false)
    #expect(model.values[0].currentValue == 0.6)

    // Toggling mute on a display is a no-op.
    model.toggleMute(.displayDevice(10))
    #expect(model.values[1].isMuted == false)

    let mutes = recordedMutes.withLock { $0 }
    #expect(mutes.count == 2)
    #expect(mutes[0].0 == 1 && mutes[0].1 == true)
    #expect(mutes[1].0 == 1 && mutes[1].1 == false)
  }

  @Test("refreshNow updates external changes to volume, mute, name, and brightness")
  func refreshNow() async {
    let state = Mutex<(name: String, volume: Float, muted: Bool, brightness: Float)>(
      ("Speakers", 0.5, false, 0.5)
    )

    let model = Model(
      audioToolboxClient: .init(
        outputDevices: { [.init(id: 1, name: state.withLock { $0.name })] },
        getVolume: { _ in state.withLock { $0.volume } },
        setVolume: { _, _ in },
        isMuted: { _ in state.withLock { $0.muted } },
        setMuted: { _, _ in },
        observeOutputDevices: { _ in {} },
      ),
      brightnessClient: .init(
        displays: { [.init(id: 10, name: "Display")] },
        getBrightness: { _ in state.withLock { $0.brightness } },
        setBrightness: { _, _ in },
        observeDisplays: { _ in {} },
      ),
    )

    state.withLock {
      $0 = ("Headphones", 0.25, true, 0.8)
    }

    await model.refreshNow()

    #expect(model.values == [
      AdjustableMetric(kind: .outputDevice(1), deviceName: "Headphones", currentValue: 0.25, isMuted: true),
      AdjustableMetric(kind: .displayDevice(10), deviceName: "Display", currentValue: 0.8),
    ])
  }

  @Test("AdjustableMetric symbols, formatted values, and accessibility descriptions")
  func metricPresentation() {
    let low = AdjustableMetric(kind: .outputDevice(1), deviceName: "Speakers", currentValue: 0.2, isMuted: false)
    let mid = AdjustableMetric(kind: .outputDevice(1), deviceName: "Speakers", currentValue: 0.5, isMuted: false)
    let high = AdjustableMetric(kind: .outputDevice(1), deviceName: "Speakers", currentValue: 0.85, isMuted: false)
    let muted = AdjustableMetric(kind: .outputDevice(1), deviceName: "Speakers", currentValue: 0.5, isMuted: true)
    let dimDisplay = AdjustableMetric(kind: .displayDevice(1), deviceName: "Display", currentValue: 0.3)
    let brightDisplay = AdjustableMetric(kind: .displayDevice(1), deviceName: "Display", currentValue: 0.75)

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
