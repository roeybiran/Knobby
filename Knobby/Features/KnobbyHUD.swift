import ComposableArchitecture
import Foundation

@Reducer
struct KnobbyHUD {
  @ObservableState
  struct State: Equatable {
    var focusedKind: AdjustableMetric.Kind?
    var isDragging = false
    var isVisible = false
    var metrics: IdentifiedArrayOf<AdjustableMetric> = []

    var audioMetrics: [AdjustableMetric] {
      metrics.filter {
        if case .outputDevice = $0.kind { return true }
        return false
      }
    }

    var displayMetrics: [AdjustableMetric] {
      metrics.filter {
        if case .displayDevice = $0.kind { return true }
        return false
      }
    }
  }

  enum Action {
    case appeared
    case decreaseKeyPressed
    case dismissRequested
    case focusNextKeyPressed
    case focusPreviousKeyPressed
    case increaseKeyPressed
    case maximizeKeyPressed
    case metricsLoaded(IdentifiedArrayOf<AdjustableMetric>)
    case minimizeKeyPressed
    case muteButtonTapped(AdjustableMetric.Kind)
    case muteKeyPressed
    case pollingTicked
    case refreshRequested
    case rowTapped(AdjustableMetric.Kind)
    case showRequested
    case sliderChanged(AdjustableMetric.Kind, Float)
    case sliderDragChanged(Bool)
  }

  nonisolated enum CancelID: Hashable, Sendable {
    case observeDevices
    case observeScreens
    case polling
    case refresh
  }

  @Dependency(\.audioObjectClient) var audioObjectClient
  @Dependency(\.continuousClock) var clock
  @Dependency(\.displayServicesClient) var displayServicesClient
  @Dependency(\.screenClient) var screenClient

  var body: some Reducer<State, Action> {
    Reduce { state, action in
      switch action {
      case .appeared:
        let audioClient = audioObjectClient
        let screenClient = screenClient
        return .merge(
          refreshEffect(),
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

      case .showRequested:
        state.isVisible = true
        if state.focusedKind == nil || state.metrics[id: state.focusedKind!] == nil {
          state.focusedKind = state.metrics.first?.id
        }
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
        state.isVisible = false
        state.isDragging = false
        return .merge(
          .cancel(id: CancelID.polling),
          .cancel(id: CancelID.refresh),
        )

      case .pollingTicked:
        guard state.isVisible, !state.isDragging else { return .none }
        return refreshEffect()

      case .refreshRequested:
        return refreshEffect()

      case .metricsLoaded(let newMetrics):
        if state.metrics != newMetrics {
          state.metrics = newMetrics
        }
        if let focused = state.focusedKind, state.metrics[id: focused] != nil {
          return .none
        }
        state.focusedKind = state.metrics.first?.id
        return .none

      case .focusNextKeyPressed:
        moveFocus(in: &state, offset: 1)
        return .none

      case .focusPreviousKeyPressed:
        moveFocus(in: &state, offset: -1)
        return .none

      case .rowTapped(let kind):
        state.focusedKind = kind
        return .none

      case .increaseKeyPressed:
        guard let kind = activeKind(in: state), let metric = state.metrics[id: kind] else {
          return .none
        }
        return applyValue(metric.currentValue + 0.1, for: kind, in: &state)

      case .decreaseKeyPressed:
        guard let kind = activeKind(in: state), let metric = state.metrics[id: kind] else {
          return .none
        }
        return applyValue(metric.currentValue - 0.1, for: kind, in: &state)

      case .maximizeKeyPressed:
        guard let kind = activeKind(in: state) else { return .none }
        return applyValue(1, for: kind, in: &state)

      case .minimizeKeyPressed:
        guard let kind = activeKind(in: state) else { return .none }
        return applyValue(0, for: kind, in: &state)

      case .muteKeyPressed:
        guard let kind = activeKind(in: state) else { return .none }
        return toggleMute(for: kind, in: &state)

      case .muteButtonTapped(let kind):
        state.focusedKind = kind
        return toggleMute(for: kind, in: &state)

      case .sliderChanged(let kind, let value):
        state.focusedKind = kind
        return applyValue(value, for: kind, in: &state)

      case .sliderDragChanged(let isDragging):
        state.isDragging = isDragging
        return .none
      }
    }
  }

  // MARK: Private

  private func activeKind(in state: State) -> AdjustableMetric.Kind? {
    if let focused = state.focusedKind, state.metrics[id: focused] != nil {
      return focused
    }
    return state.metrics.first?.id
  }

  private func moveFocus(in state: inout State, offset: Int) {
    guard !state.metrics.isEmpty else {
      state.focusedKind = nil
      return
    }
    guard
      let current = state.focusedKind,
      let index = state.metrics.index(id: current)
    else {
      state.focusedKind = state.metrics.first?.id
      return
    }
    let count = state.metrics.count
    let nextIndex = (index + offset % count + count) % count
    state.focusedKind = state.metrics[nextIndex].id
  }

  private func applyValue(
    _ value: Float,
    for kind: AdjustableMetric.Kind,
    in state: inout State,
  ) -> Effect<Action> {
    guard var metric = state.metrics[id: kind] else { return .none }
    let clamped = max(0, min(1, value))
    metric.currentValue = clamped

    switch kind {
    case .outputDevice(let deviceID):
      if clamped > .zero {
        metric.isMuted = false
      }
      state.metrics[id: kind] = metric
      let audioClient = audioObjectClient
      return .run { _ in
        audioClient.setVolume(clamped, for: deviceID)
      }

    case .displayDevice(let displayID):
      state.metrics[id: kind] = metric
      let brightnessClient = displayServicesClient
      return .run { _ in
        brightnessClient.setBrightness(displayID, clamped)
      }
    }
  }

  private func toggleMute(
    for kind: AdjustableMetric.Kind,
    in state: inout State,
  ) -> Effect<Action> {
    guard
      case .outputDevice(let deviceID) = kind,
      var metric = state.metrics[id: kind]
    else { return .none }

    metric.isMuted.toggle()
    let nextMuted = metric.isMuted
    state.metrics[id: kind] = metric
    let audioClient = audioObjectClient

    return .run { _ in
      audioClient.setMuted(nextMuted, for: deviceID)
    }
  }

  private func refreshEffect() -> Effect<Action> {
    let screens = screenClient.screens()
    let audioClient = audioObjectClient
    let brightnessClient = displayServicesClient

    return .run { send in
      let metrics = await Self.fetchMetrics(
        audioClient: audioClient,
        brightnessClient: brightnessClient,
        screens: screens,
      )
      await send(.metricsLoaded(metrics))
    }
    .cancellable(id: CancelID.refresh, cancelInFlight: true)
  }

  @concurrent
  private static func fetchMetrics(
    audioClient: AudioObjectClient,
    brightnessClient: DisplayServicesClient,
    screens: [ScreenClient.Screen],
  ) async -> IdentifiedArrayOf<AdjustableMetric> {
    let outputMetrics = audioClient.outputDevices().map { device in
      AdjustableMetric(
        kind: .outputDevice(device.id),
        deviceName: device.name,
        currentValue: audioClient.volume(for: device.id),
        isMuted: audioClient.isMuted(device.id),
      )
    }
    let displayMetrics = screens.compactMap { screen -> AdjustableMetric? in
      guard let brightness = brightnessClient.getBrightness(screen.id) else { return nil }
      return AdjustableMetric(
        kind: .displayDevice(screen.id),
        deviceName: screen.name,
        currentValue: brightness,
      )
    }
    return IdentifiedArray(uniqueElements: outputMetrics + displayMetrics)
  }
}
