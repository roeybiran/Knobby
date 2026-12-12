import AppKit
import Foundation

nonisolated struct BrightnessClient: Sendable {
  struct Display: Identifiable, Hashable, Sendable {
    let id: CGDirectDisplayID
    let name: String
  }

  static let liveValue = Self(
    displays: {
      NSScreen.screens.compactMap { screen in
        guard
          let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        else { return nil }
        return Display(id: displayID, name: screen.localizedName)
      }
    },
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
    observeDisplays: { onChange in
      let observer = NotificationCenter.default.addObserver(
        forName: NSApplication.didChangeScreenParametersNotification,
        object: nil,
        queue: .main,
      ) { _ in
        onChange()
      }

      return {
        NotificationCenter.default.removeObserver(observer)
      }
    },
  )

  var displays: @MainActor @Sendable () -> [Display]
  var getBrightness: @Sendable (_ displayID: CGDirectDisplayID) -> Float?
  var setBrightness: @Sendable (_ displayID: CGDirectDisplayID, _ value: Float) -> Void
  var observeDisplays: @MainActor @Sendable (@escaping @Sendable () -> Void) -> @MainActor () -> Void
}
