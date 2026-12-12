import Dependencies
import DependenciesMacros
import ServiceManagement

// MARK: - LoginItemClient

@DependencyClient
nonisolated struct LoginItemClient: Sendable {
  var status: @Sendable () -> SMAppService.Status = { .notRegistered }
  var register: @Sendable () throws -> Void
  var unregister: @Sendable () throws -> Void
}

// MARK: DependencyKey

extension LoginItemClient: DependencyKey {
  static var liveValue: Self {
    Self(
      status: { SMAppService.mainApp.status },
      register: { try SMAppService.mainApp.register() },
      unregister: { try SMAppService.mainApp.unregister() },
    )
  }

  static let testValue = Self()
}

extension DependencyValues {
  nonisolated var loginItemClient: LoginItemClient {
    get { self[LoginItemClient.self] }
    set { self[LoginItemClient.self] = newValue }
  }
}
