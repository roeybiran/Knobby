import CoreGraphics
import Dependencies
import DependenciesMacros

// MARK: - DisplayServicesClient

@DependencyClient
struct DisplayServicesClient: Sendable {
  typealias BrightnessCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void

  var getBrightness: @Sendable (
    _ displayID: CGDirectDisplayID,
    _ brightness: UnsafeMutablePointer<Float>,
  ) -> Int32 = { _, _ in -1 }

  var setBrightness: @Sendable (
    _ displayID: CGDirectDisplayID,
    _ brightness: Float,
  ) -> Int32 = { _, _ in -1 }

  var registerForBrightnessChangeNotifications: @Sendable (
    _ displayID: CGDirectDisplayID,
    _ observer: UnsafeMutableRawPointer,
    _ callback: BrightnessCallback,
  ) -> Int32 = { _, _, _ in -1 }

  var unregisterForBrightnessChangeNotifications: @Sendable (
    _ displayID: CGDirectDisplayID,
    _ observer: UnsafeMutableRawPointer,
  ) -> Int32 = { _, _ in -1 }
}

// MARK: DependencyKey

extension DisplayServicesClient: DependencyKey {
  static let liveValue = Self(
    getBrightness: { _DisplayServicesGetBrightness($0, $1) },
    setBrightness: { _DisplayServicesSetBrightness($0, $1) },
    registerForBrightnessChangeNotifications: {
      _DisplayServicesRegisterForBrightnessChangeNotifications($0, $1, $2)
    },
    unregisterForBrightnessChangeNotifications: {
      _DisplayServicesUnregisterForBrightnessChangeNotifications($0, $1)
    },
  )

  static let testValue = Self()
}

extension DependencyValues {
  var displayServicesClient: DisplayServicesClient {
    get { self[DisplayServicesClient.self] }
    set { self[DisplayServicesClient.self] = newValue }
  }
}

@_silgen_name("DisplayServicesGetBrightness")
private func _DisplayServicesGetBrightness(
  _ displayID: CGDirectDisplayID,
  _ brightness: UnsafeMutablePointer<Float>,
) -> Int32

@_silgen_name("DisplayServicesSetBrightness")
private func _DisplayServicesSetBrightness(
  _ displayID: CGDirectDisplayID,
  _ brightness: Float,
) -> Int32

@_silgen_name("DisplayServicesRegisterForBrightnessChangeNotifications")
private func _DisplayServicesRegisterForBrightnessChangeNotifications(
  _ displayID: CGDirectDisplayID,
  _ observer: UnsafeMutableRawPointer,
  _ callback: DisplayServicesClient.BrightnessCallback,
) -> Int32

@_silgen_name("DisplayServicesUnregisterForBrightnessChangeNotifications")
private func _DisplayServicesUnregisterForBrightnessChangeNotifications(
  _ displayID: CGDirectDisplayID,
  _ observer: UnsafeMutableRawPointer,
) -> Int32
