import CoreGraphics
import Darwin

nonisolated enum DisplayServices {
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
