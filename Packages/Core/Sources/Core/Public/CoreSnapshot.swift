import Foundation

public struct CoreSnapshot: Hashable, Sendable {
  public init(controls: [DeviceControl] = []) {
    self.controls = controls
  }

  public var controls: [DeviceControl]

}
