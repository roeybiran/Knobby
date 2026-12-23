import Core

extension DeviceControl {
  var imageName: String {
    switch kind {
    case .audioOutput:
      if isMuted || currentValue <= .zero {
        "speaker.slash.fill"
      } else if currentValue < 0.34 {
        "speaker.wave.1.fill"
      } else if currentValue < 0.67 {
        "speaker.wave.2.fill"
      } else {
        "speaker.wave.3.fill"
      }

    case .display:
      currentValue < 0.5 ? "sun.min.fill" : "sun.max.fill"
    }
  }

  var formattedValue: String {
    switch kind {
    case .audioOutput where isMuted:
      "Muted"
    case .audioOutput, .display:
      "\(Int((currentValue * 100).rounded()))%"
    }
  }

  var imageAccessibilityDescription: String {
    switch kind {
    case .audioOutput:
      isMuted ? "Muted volume" : "Volume"
    case .display:
      "Brightness"
    }
  }
}
