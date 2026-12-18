import CoreGraphics
import Dependencies
import DependenciesMacros
import Synchronization

// MARK: - DisplayServicesClient

@DependencyClient
nonisolated struct DisplayServicesClient: Sendable {
  var getBrightness: @Sendable (_ displayID: CGDirectDisplayID) -> Float? = { _ in nil }
  var setBrightness: @Sendable (_ displayID: CGDirectDisplayID, _ value: Float) -> Void
  var brightnessChanges: @Sendable (_ displayIDs: [CGDirectDisplayID]) -> AsyncStream<Void> = { _ in .never }
}

// MARK: DependencyKey

extension DisplayServicesClient: DependencyKey {
  static let liveValue = Self(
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
        let rawObserver = BrightnessObserverRegistry.register {
          continuation.yield()
        }
        nonisolated(unsafe) let observerPointer = rawObserver

        let callback: DisplayServices.BrightnessCallback = { observer, _ in
          guard let observer else { return }
          BrightnessObserverRegistry.fire(observer)
        }

        for displayID in displayIDs {
          _ = register(displayID, observerPointer, callback)
        }

        continuation.onTermination = { _ in
          BrightnessObserverRegistry.unregister(observerPointer)
          for displayID in displayIDs {
            _ = unregister(displayID, observerPointer)
          }
        }
      }
    },
  )

  static let testValue = Self()
}

extension DependencyValues {
  nonisolated var displayServicesClient: DisplayServicesClient {
    get { self[DisplayServicesClient.self] }
    set { self[DisplayServicesClient.self] = newValue }
  }
}

// MARK: - BrightnessObserverRegistry

private nonisolated enum BrightnessObserverRegistry {
  private struct State {
    var nextToken = 1
    var handlers: [Int: @Sendable () -> Void] = [:]
  }

  private static let state = Mutex(State())

  static func register(_ handler: @escaping @Sendable () -> Void) -> UnsafeMutableRawPointer {
    let token = state.withLock { state in
      let token = state.nextToken
      state.nextToken &+= 1
      if state.nextToken == 0 {
        state.nextToken = 1
      }
      state.handlers[token] = handler
      return token
    }
    return UnsafeMutableRawPointer(bitPattern: token)!
  }

  static func unregister(_ pointer: UnsafeMutableRawPointer) {
    let token = Int(bitPattern: pointer)
    state.withLock { state in
      _ = state.handlers.removeValue(forKey: token)
    }
  }

  static func fire(_ pointer: UnsafeMutableRawPointer) {
    let token = Int(bitPattern: pointer)
    let handler = state.withLock { $0.handlers[token] }
    handler?()
  }
}
