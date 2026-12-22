import Foundation

public struct ControlsSnapshot: Hashable, Sendable {
  public var controls: [DeviceControl]

  public init(controls: [DeviceControl] = []) {
    self.controls = controls
  }
}
