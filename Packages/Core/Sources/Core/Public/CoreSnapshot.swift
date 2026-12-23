import Foundation

public struct CoreSnapshot: Hashable, Sendable {
  public var controls: [DeviceControl]

  public init(controls: [DeviceControl] = []) {
    self.controls = controls
  }
}
