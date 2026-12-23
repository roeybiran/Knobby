import AudioToolbox
import CoreGraphics
import Foundation

public enum CoreCommand: Hashable, Sendable {
  case setVolume(AudioDeviceID, Float)
  case setMuted(AudioDeviceID, Bool)
  case setBrightness(CGDirectDisplayID, Float)
}
