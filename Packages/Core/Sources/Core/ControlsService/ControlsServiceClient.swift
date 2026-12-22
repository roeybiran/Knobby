import Dependencies
import DependenciesMacros
import Foundation

// MARK: - ControlsServiceClient

@DependencyClient
public struct ControlsServiceClient: Sendable {
  public var start: @Sendable () async -> AsyncStream<ControlsSnapshot> = {
    AsyncStream { $0.finish() }
  }
  public var setActiveMonitoring: @Sendable (_ active: Bool) async -> Void
  public var refresh: @Sendable () async -> Void
  public var performCommand: @Sendable (_ command: ControlsCommand) async -> Void
}

// MARK: DependencyKey

extension ControlsServiceClient: DependencyKey {
  public static let liveValue = Self(
    start: { await Self.service.start() },
    setActiveMonitoring: { await Self.service.setActiveMonitoring($0) },
    refresh: { await Self.service.refresh() },
    performCommand: { await Self.service.performCommand($0) },
  )

  public static let testValue = Self()

  private static let service = ControlsService()
}

extension DependencyValues {
  public var controlsServiceClient: ControlsServiceClient {
    get { self[ControlsServiceClient.self] }
    set { self[ControlsServiceClient.self] = newValue }
  }
}
