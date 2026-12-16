import CoreGraphics
import Dependencies
import DependenciesMacros

// MARK: - DisplayServicesClient

@DependencyClient
nonisolated struct DisplayServicesClient: Sendable {
  var getBrightness: @Sendable (_ displayID: CGDirectDisplayID) -> Float? = { _ in nil }
  var setBrightness: @Sendable (_ displayID: CGDirectDisplayID, _ value: Float) -> Void
  var brightnessChanges: @Sendable (_ displayIDs: [CGDirectDisplayID]) -> AsyncStream<Void> = { _ in .never }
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
      brightnessChanges: { displayIDs in
        guard
          !displayIDs.isEmpty,
          let register = DisplayServices.registerForBrightnessChanges,
          let unregister = DisplayServices.unregisterForBrightnessChanges
        else { return .never }

        return AsyncStream { continuation in
          let box = BrightnessObserverBox {
            continuation.yield()
          }
          let rawObserver = Unmanaged.passRetained(box).toOpaque()
          nonisolated(unsafe) let observerPointer = rawObserver

          let callback: DisplayServices.BrightnessCallback = { observer, _ in
            guard let observer else { return }
            Unmanaged<BrightnessObserverBox>.fromOpaque(observer).takeUnretainedValue().onChange()
          }

          for displayID in displayIDs {
            _ = register(displayID, observerPointer, callback)
          }

          continuation.onTermination = { _ in
            for displayID in displayIDs {
              _ = unregister(displayID, observerPointer)
            }
            Unmanaged<BrightnessObserverBox>.fromOpaque(observerPointer).release()
          }
        }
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

// MARK: - BrightnessObserverBox

private nonisolated final class BrightnessObserverBox: Sendable {
  let onChange: @Sendable () -> Void

  init(onChange: @escaping @Sendable () -> Void) {
    self.onChange = onChange
  }
}
