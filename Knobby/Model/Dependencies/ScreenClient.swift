import AppKit
import Dependencies
import DependenciesMacros

// MARK: - ScreenClient

@DependencyClient
nonisolated struct ScreenClient: Sendable {
  struct Screen: Identifiable, Hashable, Sendable {
    let id: CGDirectDisplayID
    let name: String
  }

  var screens: @MainActor @Sendable () -> [Screen] = { [] }
  var screenParameterChanges: @Sendable () -> AsyncStream<Void> = { .never }
}

// MARK: DependencyKey

extension ScreenClient: DependencyKey {
  static var liveValue: Self {
    Self(
      screens: {
        NSScreen.screens.compactMap { screen in
          guard
            let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
          else { return nil }
          return Screen(id: displayID, name: screen.localizedName)
        }
      },
      screenParameterChanges: {
        AsyncStream { continuation in
          let task = Task {
            for await _ in NotificationCenter.default.notifications(
              named: NSApplication.didChangeScreenParametersNotification
            ) {
              continuation.yield()
            }
            continuation.finish()
          }
          continuation.onTermination = { _ in
            task.cancel()
          }
        }
      },
    )
  }

  static let testValue = Self()
}

extension DependencyValues {
  nonisolated var displayScreenClient: ScreenClient {
    get { self[ScreenClient.self] }
    set { self[ScreenClient.self] = newValue }
  }
}
