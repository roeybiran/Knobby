import ComposableArchitecture
import Foundation
import RBKit

@Reducer
struct ControlsFeature {
  @ObservableState
  struct State: Equatable {
    var controls: IdentifiedArrayOf<DeviceControl> = []
    var isVisible = false

    var audioControls: [DeviceControl] {
      controls.filter(\.isAudio)
    }

    var displayControls: [DeviceControl] {
      controls.filter { !$0.isAudio }
    }
  }

  enum Action {
    case appLaunched
    case appWillTerminate
    case controlsLoaded(IdentifiedArrayOf<DeviceControl>)
    case decrease(DeviceControl.Kind)
    case dismissRequested
    case increase(DeviceControl.Kind)
    case maximize(DeviceControl.Kind)
    case minimize(DeviceControl.Kind)
    case muteToggled(DeviceControl.Kind)
    case pollingTicked
    case refreshRequested
    case showRequested
    case toggleRequested
    case valueChanged(DeviceControl.Kind, Float)
  }

  nonisolated enum CancelID: Hashable, Sendable {
    case hotKey
    case observeDevices
    case observeScreens
    case polling
    case refresh
  }

  @Dependency(\.audioObjectClient) var audioObjectClient
  @Dependency(\.continuousClock) var clock
  @Dependency(\.displayServicesClient) var displayServicesClient
  @Dependency(\.hotKeyManagerClient) var hotKeyManagerClient
  @Dependency(\.displayScreenClient) var screenClient

  var body: some Reducer<State, Action> {
    Reduce { state, action in
      switch action {
      case .appLaunched:
        hotKeyManagerClient.start()
        let audioClient = audioObjectClient
        let screenClient = screenClient
        let hotKeyManager = hotKeyManagerClient
        return .merge(
          refreshEffect(),
          .run { send in
            for await event in await hotKeyManager.presses(.toggleKnobby) where event == .keyDown {
              await send(.toggleRequested)
            }
          }
          .cancellable(id: CancelID.hotKey, cancelInFlight: true),
          .run { send in
            for await _ in audioClient.outputDeviceChanges() {
              await send(.refreshRequested)
            }
          }
          .cancellable(id: CancelID.observeDevices, cancelInFlight: true),
          .run { send in
            for await _ in screenClient.screenParameterChanges() {
              await send(.refreshRequested)
            }
          }
          .cancellable(id: CancelID.observeScreens, cancelInFlight: true),
        )

      case .appWillTerminate:
        hotKeyManagerClient.stop()
        return .merge(
          .cancel(id: CancelID.hotKey),
          .cancel(id: CancelID.observeDevices),
          .cancel(id: CancelID.observeScreens),
          .cancel(id: CancelID.polling),
          .cancel(id: CancelID.refresh),
        )

      case .toggleRequested:
        return state.isVisible
          ? .send(.dismissRequested)
          : .send(.showRequested)

      case .showRequested:
        state.isVisible = true
        let clock = clock
        return .merge(
          refreshEffect(),
          .run { send in
            for await _ in clock.timer(interval: .milliseconds(500)) {
              await send(.pollingTicked)
            }
          }
          .cancellable(id: CancelID.polling, cancelInFlight: true),
        )

      case .dismissRequested:
        guard state.isVisible else { return .none }
        state.isVisible = false
        return .merge(
          .cancel(id: CancelID.polling),
          .cancel(id: CancelID.refresh),
        )

      case .pollingTicked:
        guard state.isVisible else { return .none }
        return refreshEffect()

      case .refreshRequested:
        return refreshEffect()

      case .controlsLoaded(let newControls):
        if state.controls != newControls {
          state.controls = newControls
        }
        return .none

      case .increase(let kind):
        guard let control = state.controls[id: kind] else { return .none }
        return applyValue(control.currentValue + 0.1, for: kind, in: &state)

      case .decrease(let kind):
        guard let control = state.controls[id: kind] else { return .none }
        return applyValue(control.currentValue - 0.1, for: kind, in: &state)

      case .maximize(let kind):
        return applyValue(1, for: kind, in: &state)

      case .minimize(let kind):
        return applyValue(0, for: kind, in: &state)

      case .valueChanged(let kind, let value):
        return applyValue(value, for: kind, in: &state)

      case .muteToggled(let kind):
        guard
          case .audioOutput(let deviceID) = kind,
          var control = state.controls[id: kind]
        else { return .none }

        control.isMuted.toggle()
        let nextMuted = control.isMuted
        state.controls[id: kind] = control
        let audioClient = audioObjectClient

        return .run { _ in
          audioClient.setMuted(nextMuted, for: deviceID)
        }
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

    switch kind {
    case .audioOutput(let deviceID):
      if clamped > .zero {
        control.isMuted = false
      }
      state.controls[id: kind] = control
      let audioClient = audioObjectClient
      return .run { _ in
        audioClient.setVolume(clamped, for: deviceID)
      }

    case .display(let displayID):
      state.controls[id: kind] = control
      let brightnessClient = displayServicesClient
      return .run { _ in
        brightnessClient.setBrightness(displayID, clamped)
      }
    }
  }

  private func refreshEffect() -> Effect<Action> {
    let screens = screenClient.screens()
    let audioClient = audioObjectClient
    let brightnessClient = displayServicesClient

    return .run { send in
      let controls = await Self.fetchControls(
        audioClient: audioClient,
        brightnessClient: brightnessClient,
        screens: screens,
      )
      await send(.controlsLoaded(controls))
    }
    .cancellable(id: CancelID.refresh, cancelInFlight: true)
  }

  @concurrent
  private static func fetchControls(
    audioClient: AudioObjectClient,
    brightnessClient: DisplayServicesClient,
    screens: [ScreenClient.Screen],
  ) async -> IdentifiedArrayOf<DeviceControl> {
    let audioControls = audioClient.outputDevices().map { device in
      DeviceControl(
        kind: .audioOutput(device.id),
        deviceName: device.name,
        currentValue: audioClient.volume(for: device.id),
        isMuted: audioClient.isMuted(device.id),
      )
    }
    let displayControls = screens.compactMap { screen -> DeviceControl? in
      guard let brightness = brightnessClient.getBrightness(screen.id) else { return nil }
      return DeviceControl(
        kind: .display(screen.id),
        deviceName: screen.name,
        currentValue: brightness,
      )
    }
    return IdentifiedArray(uniqueElements: audioControls + displayControls)
  }
}
