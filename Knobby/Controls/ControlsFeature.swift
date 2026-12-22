import ComposableArchitecture
import Core
import CoreGraphics
import Foundation
import RBKit

@Reducer
struct ControlsFeature {
  @ObservableState
  struct State: Equatable {
    var controls: IdentifiedArrayOf<DeviceControl> = []
    var focusedKind: DeviceControl.Kind?
    var isVisible = false
    var targetScreenFrame: CGRect?

    var audioControls: [DeviceControl] {
      controls.filter(\.isAudio)
    }

    var displayControls: [DeviceControl] {
      controls.filter { !$0.isAudio }
    }

    var effectiveFocusedKind: DeviceControl.Kind? {
      if let focusedKind, controls[id: focusedKind] != nil {
        return focusedKind
      }
      return controls.first?.id
    }
  }

  enum Action {
    case appLaunched
    case appWillTerminate
    case cancelPressed
    case decreaseKeyPressed
    case dismissRequested
    case focusChanged(DeviceControl.Kind?)
    case increaseKeyPressed
    case maximizeKeyPressed
    case minimizeKeyPressed
    case muteButtonTapped(DeviceControl.Kind)
    case muteKeyPressed
    case reopenRequested
    case showRequested
    case sliderChanged(DeviceControl.Kind, Float)
    case snapshotUpdated(ControlsSnapshot)
    case toggleRequested
    case windowResignedKey
  }

  nonisolated enum CancelID: Hashable, Sendable {
    case hotKey
    case observeControls
  }

  @Dependency(\.controlsServiceClient) var controlsServiceClient
  @Dependency(\.hotKeyManagerClient) var hotKeyManagerClient
  @Dependency(\.preferredScreenClient) var preferredScreenClient

  var body: some Reducer<State, Action> {
    Reduce { state, action in
      switch action {
      case .appLaunched:
        hotKeyManagerClient.start()
        let controlsService = controlsServiceClient
        let hotKeyManager = hotKeyManagerClient
        return .merge(
          .run { send in
            for await snapshot in await controlsService.start() {
              await send(.snapshotUpdated(snapshot))
            }
          }
          .cancellable(id: CancelID.observeControls, cancelInFlight: true),
          .run { send in
            for await event in await hotKeyManager.presses(.toggleKnobby) where event == .keyDown {
              await send(.toggleRequested)
            }
          }
          .cancellable(id: CancelID.hotKey, cancelInFlight: true),
        )

      case .appWillTerminate:
        hotKeyManagerClient.stop()
        return .merge(
          .cancel(id: CancelID.hotKey),
          .cancel(id: CancelID.observeControls),
        )

      case .toggleRequested:
        return state.isVisible
          ? .send(.dismissRequested)
          : .send(.showRequested)

      case .reopenRequested, .showRequested:
        state.isVisible = true
        state.targetScreenFrame = preferredScreenClient.preferredScreen()?.frame
        if state.focusedKind == nil || state.controls[id: state.focusedKind!] == nil {
          state.focusedKind = state.controls.first?.id
        }
        let controlsService = controlsServiceClient
        return .run { _ in
          await controlsService.setActiveMonitoring(true)
          await controlsService.refresh()
        }

      case .cancelPressed, .dismissRequested, .windowResignedKey:
        guard state.isVisible else { return .none }
        state.isVisible = false
        let controlsService = controlsServiceClient
        return .run { _ in
          await controlsService.setActiveMonitoring(false)
        }

      case .snapshotUpdated(let snapshot):
        let newControls = IdentifiedArray(snapshot.controls, uniquingIDsWith: { first, _ in first })
        if state.controls != newControls {
          state.controls = newControls
        }
        if let focused = state.focusedKind, state.controls[id: focused] == nil {
          state.focusedKind = state.controls.first?.id
        } else if state.focusedKind == nil {
          state.focusedKind = state.controls.first?.id
        }
        return .none

      case .focusChanged(let kind):
        state.focusedKind = kind
        return .none

      case .increaseKeyPressed:
        guard let kind = state.effectiveFocusedKind, let control = state.controls[id: kind] else {
          return .none
        }
        return applyValue(control.currentValue + .CONTROL_STEP, for: kind, in: &state)

      case .decreaseKeyPressed:
        guard let kind = state.effectiveFocusedKind, let control = state.controls[id: kind] else {
          return .none
        }
        return applyValue(control.currentValue - .CONTROL_STEP, for: kind, in: &state)

      case .maximizeKeyPressed:
        guard let kind = state.effectiveFocusedKind else { return .none }
        return applyValue(1, for: kind, in: &state)

      case .minimizeKeyPressed:
        guard let kind = state.effectiveFocusedKind else { return .none }
        return applyValue(0, for: kind, in: &state)

      case .muteKeyPressed:
        guard let kind = state.effectiveFocusedKind else { return .none }
        return toggleMute(for: kind, in: &state)

      case .muteButtonTapped(let kind):
        state.focusedKind = kind
        return toggleMute(for: kind, in: &state)

      case .sliderChanged(let kind, let value):
        state.focusedKind = kind
        return applyValue(value, for: kind, in: &state)
      }
    }
  }

  // MARK: Private

  private func applyValue(
    _ value: Float,
    for kind: DeviceControl.Kind,
    in state: inout State,
  ) -> Effect<Action> {
    guard var control = state.controls[id: kind] else { return .none }
    let clamped = max(0, min(1, value))
    control.currentValue = clamped
    let controlsService = controlsServiceClient

    switch kind {
    case .audioOutput(let deviceID):
      if clamped > .zero {
        control.isMuted = false
      }
      state.controls[id: kind] = control
      return .run { _ in
        await controlsService.performCommand(.setVolume(deviceID, clamped))
      }

    case .display(let displayID):
      state.controls[id: kind] = control
      return .run { _ in
        await controlsService.performCommand(.setBrightness(displayID, clamped))
      }
    }
  }

  private func toggleMute(
    for kind: DeviceControl.Kind,
    in state: inout State,
  ) -> Effect<Action> {
    guard
      case .audioOutput(let deviceID) = kind,
      var control = state.controls[id: kind]
    else { return .none }

    control.isMuted.toggle()
    let nextMuted = control.isMuted
    state.controls[id: kind] = control
    let controlsService = controlsServiceClient

    return .run { _ in
      await controlsService.performCommand(.setMuted(deviceID, nextMuted))
    }
  }
}
