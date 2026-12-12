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
      if isMuted || currentValue <= .zero {
        "speaker.slash.fill"
      } else if currentValue < 0.34 {
        "speaker.wave.1.fill"
      } else if currentValue < 0.67 {
        "speaker.wave.2.fill"
      } else {
        "speaker.wave.3.fill"
      }
    case .displayDevice:
      currentValue < 0.5 ? "sun.min.fill" : "sun.max.fill"
    }
  }

  var formattedValue: String {
    switch kind {
    case .outputDevice where isMuted:
      "Muted"
    case .outputDevice, .displayDevice:
      "\(Int((currentValue * 100).rounded()))%"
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
