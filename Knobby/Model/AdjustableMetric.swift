import AudioToolbox
import CoreGraphics
import Foundation

nonisolated struct AdjustableMetric: Identifiable, Hashable, Sendable {
  enum Kind: Hashable, Sendable {
    case outputDevice(AudioDeviceID)
    case displayDevice(CGDirectDisplayID)
  }

  let kind: Kind
  let deviceName: String
  var currentValue: Float
  var isMuted = false

  var id: Kind {
    kind
  }

  var imageName: String {
    switch kind {
    case .outputDevice:
      isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
    case .displayDevice:
      "sun.max.fill"
    }
  }

  var imageAccessibilityDescription: String {
    switch kind {
    case .outputDevice:
      isMuted ? "Muted volume" : "Volume"
    case .displayDevice:
      "Brightness"
    }
  }
}
