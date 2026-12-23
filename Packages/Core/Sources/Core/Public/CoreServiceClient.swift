import Dependencies
import DependenciesMacros
import Foundation

// MARK: - CoreServiceClient

@DependencyClient
public struct CoreServiceClient: Sendable {
  public var start: @Sendable () async -> AsyncStream<CoreSnapshot> = {
    AsyncStream { $0.finish() }
  }

  public var performCommand: @Sendable (_ command: CoreCommand) async -> Void
}

// MARK: DependencyKey

extension CoreServiceClient: DependencyKey {

  // MARK: Public

  public static let liveValue = Self(
    start: { await Self.service.start() },
    performCommand: { await Self.service.performCommand($0) },
  )

  public static let testValue = Self()

  // MARK: Private

  private static let service = CoreService()
}

extension DependencyValues {
  public var coreServiceClient: CoreServiceClient {
    get { self[CoreServiceClient.self] }
    set { self[CoreServiceClient.self] = newValue }
  }
}
