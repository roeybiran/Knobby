import AudioToolbox
import ComposableArchitecture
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

    var audioDeviceIDs: [AudioDeviceID] {
      controls.compactMap {
        if case .audioOutput(let id) = $0.kind { return id }
        return nil
      }
    }

    var displayIDs: [CGDirectDisplayID] {
      controls.compactMap {
        if case .display(let id) = $0.kind { return id }
        return nil
      }
    }
  }

  enum Action {
    case appLaunched
    case appWillTerminate
    case cancelPressed
    case controlsLoaded(IdentifiedArrayOf<DeviceControl>)
    case decreaseKeyPressed
    case dismissRequested
    case externalLevelChanged
    case focusChanged(DeviceControl.Kind?)
    case increaseKeyPressed
    case maximizeKeyPressed
    case minimizeKeyPressed
    case muteButtonTapped(DeviceControl.Kind)
    case muteKeyPressed
    case refreshRequested
    case reopenRequested
    case showRequested
    case sliderChanged(DeviceControl.Kind, Float)
    case toggleRequested
    case windowResignedKey
  }

  nonisolated enum CancelID: Hashable, Sendable {
    case debouncedRefresh
    case hotKey
    case observeAudioLevels
    case observeBrightnessLevels
    case observeDevices
    case observeScreens
    case refresh
  }

  @Dependency(\.audioObjectClient) var audioObjectClient
  @Dependency(\.continuousClock) var continuousClock
  @Dependency(\.displayServicesClient) var displayServicesClient
  @Dependency(\.displayScreenClient) var displayScreenClient
  @Dependency(\.hotKeyManagerClient) var hotKeyManagerClient
  @Dependency(\.rbAgentWindowManagerClient) var rbAgentWindowManagerClient

  var body: some Reducer<State, Action> {
    Reduce { state, action in
      switch action {
      case .appLaunched:
        hotKeyManagerClient.start()
        let audioClient = audioObjectClient
        let screenClient = displayScreenClient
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
          .cancel(id: CancelID.debouncedRefresh),
          .cancel(id: CancelID.hotKey),
          .cancel(id: CancelID.observeAudioLevels),
          .cancel(id: CancelID.observeBrightnessLevels),
          .cancel(id: CancelID.observeDevices),
          .cancel(id: CancelID.observeScreens),
          .cancel(id: CancelID.refresh),
        )

      case .toggleRequested:
        return state.isVisible
          ? .send(.dismissRequested)
          : .send(.showRequested)

      case .reopenRequested, .showRequested:
        state.isVisible = true
        state.targetScreenFrame = rbAgentWindowManagerClient.getPreferredScreen()?.frame
        if state.focusedKind == nil || state.controls[id: state.focusedKind!] == nil {
          state.focusedKind = state.controls.first?.id
        }
        return .merge(
          refreshEffect(),
          observeLevelsEffect(audioIDs: state.audioDeviceIDs, displayIDs: state.displayIDs),
        )

      case .cancelPressed, .dismissRequested, .windowResignedKey:
        guard state.isVisible else { return .none }
        state.isVisible = false
        return .merge(
          .cancel(id: CancelID.debouncedRefresh),
          .cancel(id: CancelID.observeAudioLevels),
          .cancel(id: CancelID.observeBrightnessLevels),
          .cancel(id: CancelID.refresh),
        )

      case .externalLevelChanged:
        let clock = continuousClock
        return .run { send in
          try await clock.sleep(for: .milliseconds(50))
          await send(.refreshRequested)
        }
        .cancellable(id: CancelID.debouncedRefresh, cancelInFlight: true)

      case .refreshRequested:
        return refreshEffect()

      case .controlsLoaded(let newControls):
        let oldAudioIDs = state.audioDeviceIDs
        let oldDisplayIDs = state.displayIDs
        if state.controls != newControls {
          state.controls = newControls
        }
        if let focused = state.focusedKind, state.controls[id: focused] == nil {
          state.focusedKind = state.controls.first?.id
        } else if state.focusedKind == nil {
          state.focusedKind = state.controls.first?.id
        }
        guard state.isVisible else { return .none }
        let newAudioIDs = state.audioDeviceIDs
        let newDisplayIDs = state.displayIDs
        guard newAudioIDs != oldAudioIDs || newDisplayIDs != oldDisplayIDs else {
          return .none
        }
        return observeLevelsEffect(audioIDs: newAudioIDs, displayIDs: newDisplayIDs)

      case .focusChanged(let kind):
        state.focusedKind = kind
        return .none

      case .increaseKeyPressed:
        guard let kind = state.effectiveFocusedKind, let control = state.controls[id: kind] else {
          return .none
        }
        return applyValue(control.currentValue + 0.1, for: kind, in: &state)

      case .decreaseKeyPressed:
        guard let kind = state.effectiveFocusedKind, let control = state.controls[id: kind] else {
          return .none
        }
        return applyValue(control.currentValue - 0.1, for: kind, in: &state)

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

  private func observeLevelsEffect(
    audioIDs: [AudioDeviceID],
    displayIDs: [CGDirectDisplayID],
  ) -> Effect<Action> {
    let audioClient = audioObjectClient
    let brightnessClient = displayServicesClient

    return .merge(
      .run { send in
        for await _ in audioClient.volumeAndMuteChanges(deviceIDs: audioIDs) {
          await send(.externalLevelChanged)
        }
      }
      .cancellable(id: CancelID.observeAudioLevels, cancelInFlight: true),
      .run { send in
        for await _ in brightnessClient.brightnessChanges(displayIDs: displayIDs) {
          await send(.externalLevelChanged)
        }
      }
      .cancellable(id: CancelID.observeBrightnessLevels, cancelInFlight: true),
    )
  }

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
      return .merge(
        .cancel(id: CancelID.debouncedRefresh),
        .cancel(id: CancelID.refresh),
        .run { _ in
          audioClient.setVolume(clamped, for: deviceID)
        },
      )

    case .display(let displayID):
      state.controls[id: kind] = control
      let brightnessClient = displayServicesClient
      return .merge(
        .cancel(id: CancelID.debouncedRefresh),
        .cancel(id: CancelID.refresh),
        .run { _ in
          brightnessClient.setBrightness(displayID: displayID, value: clamped)
        },
      )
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
    let audioClient = audioObjectClient

    return .merge(
      .cancel(id: CancelID.debouncedRefresh),
      .cancel(id: CancelID.refresh),
      .run { _ in
        audioClient.setMuted(nextMuted, for: deviceID)
      },
    )
  }

  private func refreshEffect() -> Effect<Action> {
    let screens = displayScreenClient.screens()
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
      guard let brightness = brightnessClient.getBrightness(displayID: screen.id) else { return nil }
      return DeviceControl(
        kind: .display(screen.id),
        deviceName: screen.name,
        currentValue: brightness,
      )
    }
    return IdentifiedArray(audioControls + displayControls, uniquingIDsWith: { first, _ in first })
  }
}
