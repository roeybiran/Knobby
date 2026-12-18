import CoreGraphics
import Darwin

nonisolated enum DisplayServices {
  typealias GetBrightnessFunc = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
  typealias SetBrightnessFunc = @convention(c) (CGDirectDisplayID, Float) -> Int32
  typealias BrightnessCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
  typealias RegisterBrightnessFunc = @convention(c) (
    CGDirectDisplayID,
    UnsafeMutableRawPointer,
    BrightnessCallback,
  ) -> Int32
  typealias UnregisterBrightnessFunc = @convention(c) (
    CGDirectDisplayID,
    UnsafeMutableRawPointer,
  ) -> Int32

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

  static let registerForBrightnessChanges: RegisterBrightnessFunc? = {
    guard
      let handle,
      let sym = dlsym(handle, "DisplayServicesRegisterForBrightnessChangeNotifications")
    else { return nil }
    return unsafeBitCast(sym, to: RegisterBrightnessFunc.self)
  }()

  static let unregisterForBrightnessChanges: UnregisterBrightnessFunc? = {
    guard
      let handle,
      let sym = dlsym(handle, "DisplayServicesUnregisterForBrightnessChangeNotifications")
    else { return nil }
    return unsafeBitCast(sym, to: UnregisterBrightnessFunc.self)
  }()
}
