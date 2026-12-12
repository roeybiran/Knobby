import CoreGraphics
import Darwin
import Dependencies
import DependenciesMacros

// MARK: - DisplayServicesClient

@DependencyClient
nonisolated struct DisplayServicesClient: Sendable {
  var getBrightness: @Sendable (_ displayID: CGDirectDisplayID) -> Float? = { _ in nil }
  var setBrightness: @Sendable (_ displayID: CGDirectDisplayID, _ value: Float) -> Void
}

// MARK: DependencyKey

extension DisplayServicesClient: DependencyKey {
  static var liveValue: Self {
    Self(
      getBrightness: { displayID in
        guard let fn = DisplayServices.getBrightness else { return nil }
        var brightness = Float.zero
        guard fn(displayID, &brightness) == 0 else { return nil }
        return brightness
      },
      setBrightness: { displayID, value in
        guard let fn = DisplayServices.setBrightness else { return }
        _ = fn(displayID, max(0, min(1, value)))
      },
    )
  }

  static let testValue = Self()
}

extension DependencyValues {
  nonisolated var displayServicesClient: DisplayServicesClient {
    get { self[DisplayServicesClient.self] }
    set { self[DisplayServicesClient.self] = newValue }
  }
}

// MARK: - DisplayServices

private nonisolated enum DisplayServices {
  typealias GetBrightnessFunc = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
  typealias SetBrightnessFunc = @convention(c) (CGDirectDisplayID, Float) -> Int32

  private nonisolated(unsafe) static let handle: UnsafeMutableRawPointer? = dlopen(
    "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
    RTLD_LAZY,
  )

  static let getBrightness: GetBrightnessFunc? = {
    guard let handle, let sym = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
    return unsafeBitCast(sym, to: GetBrightnessFunc.self)
  }()

  static let setBrightness: SetBrightnessFunc? = {
    guard let handle, let sym = dlsym(handle, "DisplayServicesSetBrightness") else { return nil }
    return unsafeBitCast(sym, to: SetBrightnessFunc.self)
  }()
}
