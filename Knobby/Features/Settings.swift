import ComposableArchitecture
import Foundation

@Reducer
struct Settings {
  @ObservableState
  struct State: Equatable {
    var launchAtLoginError: String?
    var launchesAtLogin = false
    var showsMenuBarExtra = true
  }

  enum Action {
    case alertDismissed
    case launchAtLoginToggled(Bool)
    case menuBarExtraToggled(Bool)
    case syncedWithSystem(showsMenuBarExtra: Bool)
  }

  @Dependency(\.loginItemClient) var loginItemClient

  var body: some Reducer<State, Action> {
    Reduce { state, action in
      switch action {
      case .alertDismissed:
        state.launchAtLoginError = nil
        return .none

      case .launchAtLoginToggled(let isOn):
        do {
          if isOn {
            try loginItemClient.register()
          } else {
            try loginItemClient.unregister()
          }
        } catch {
          state.launchAtLoginError = error.localizedDescription
        }
        state.launchesAtLogin = loginItemClient.status() == .enabled
        return .none

      case .menuBarExtraToggled(let isOn):
        state.showsMenuBarExtra = isOn
        return .none

      case .syncedWithSystem(let showsMenuBarExtra):
        state.launchesAtLogin = loginItemClient.status() == .enabled
        state.showsMenuBarExtra = showsMenuBarExtra
        return .none
      }
    }
  }
}
