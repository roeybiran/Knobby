import AudioToolbox
import CoreGraphics
import Foundation

public struct DeviceControl: Identifiable, Hashable, Sendable {
  public enum Kind: Hashable, Sendable {
    case audioOutput(AudioDeviceID)
    case display(CGDirectDisplayID)
  }

  public let kind: Kind
  public let deviceName: String
  public var currentValue: Float
  public var isMuted: Bool

  public init(
    kind: Kind,
    deviceName: String,
    currentValue: Float,
    isMuted: Bool = false,
  ) {
    self.kind = kind
    self.deviceName = deviceName
    self.currentValue = currentValue
    self.isMuted = isMuted
  }

  public var id: Kind {
    kind
  }

  public var isAudio: Bool {
    if case .audioOutput = kind { return true }
    return false
  }
}
