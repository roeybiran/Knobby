import CoreGraphics
import Dependencies
import Foundation

actor DisplayService {
  @Dependency(\.displayServicesClient) private var displayServicesClient
  @Dependency(\.displayScreenClient) private var displayScreenClient
  @Dependency(\.continuousClock) private var continuousClock

  private var controls = [DeviceControl]()
  private var hasEmittedInitial = false
  private var isActivelyMonitoring = false
  private var monitoredDisplayIDs = [CGDirectDisplayID]()
  private var sessionID = 0
  private var screenChangesTask: Task<Void, Never>?
  private var brightnessChangesTask: Task<Void, Never>?
  private var debounceTask: Task<Void, Never>?
  private var continuation: AsyncStream<[DeviceControl]>.Continuation?

  init() { }

  deinit {
    screenChangesTask?.cancel()
    brightnessChangesTask?.cancel()
    debounceTask?.cancel()
  }

  func start() async -> AsyncStream<[DeviceControl]> {
    stop()
    controls = []
    hasEmittedInitial = false
    isActivelyMonitoring = false
    monitoredDisplayIDs = []
    sessionID += 1
    let currentSessionID = sessionID

    let (stream, continuation) = AsyncStream.makeStream(of: [DeviceControl].self)
    self.continuation = continuation

    await refresh(ifSessionMatches: currentSessionID)

    guard self.sessionID == currentSessionID else {
      continuation.finish()
      return stream
    }

    let changes = displayScreenClient.screenParameterChanges()
    let task = Task { [weak self] in
      for await _ in changes {
        if Task.isCancelled { break }
        await self?.refresh(ifSessionMatches: currentSessionID)
      }
    }
    screenChangesTask = task

    continuation.onTermination = { [weak self] _ in
      task.cancel()
      Task {
        await self?.stop(ifSessionMatches: currentSessionID)
      }
    }

    return stream
  }

  func stop(ifSessionMatches sessionID: Int? = nil) {
    if let sessionID, self.sessionID != sessionID { return }
    screenChangesTask?.cancel()
    screenChangesTask = nil
    brightnessChangesTask?.cancel()
    brightnessChangesTask = nil
    debounceTask?.cancel()
    debounceTask = nil
    isActivelyMonitoring = false
    monitoredDisplayIDs = []
    let oldContinuation = continuation
    continuation = nil
    oldContinuation?.finish()
  }

  func setActiveMonitoring(_ active: Bool) {
    isActivelyMonitoring = active
    if active {
      syncBrightnessSubscription()
    } else {
      brightnessChangesTask?.cancel()
      brightnessChangesTask = nil
      debounceTask?.cancel()
      debounceTask = nil
      monitoredDisplayIDs = []
    }
  }

  func refresh(ifSessionMatches sessionID: Int? = nil) async {
    let targetSessionID = sessionID ?? self.sessionID
    guard self.sessionID == targetSessionID else { return }
    debounceTask?.cancel()
    debounceTask = nil

    let screens = await displayScreenClient.screens()
    guard self.sessionID == targetSessionID else { return }

    var seenIDs = Set<CGDirectDisplayID>()
    let fetched = screens.compactMap { screen -> DeviceControl? in
      guard seenIDs.insert(screen.id).inserted else { return nil }
      guard let brightness = displayServicesClient.getBrightness(screen.id) else { return nil }
      return DeviceControl(
        kind: .display(screen.id),
        deviceName: screen.name,
        currentValue: brightness,
      )
    }

    if !hasEmittedInitial || fetched != controls {
      hasEmittedInitial = true
      controls = fetched
      continuation?.yield(fetched)
    }

    if isActivelyMonitoring {
      syncBrightnessSubscription()
    }
  }

  func setBrightness(_ value: Float, for displayID: CGDirectDisplayID) {
    debounceTask?.cancel()
    debounceTask = nil

    let clamped = max(0, min(1, value))
    if let index = controls.firstIndex(where: { $0.kind == .display(displayID) }) {
      controls[index].currentValue = clamped
    }
    displayServicesClient.setBrightness(displayID, clamped)
  }

  private func syncBrightnessSubscription() {
    let displayIDs = controls.compactMap { control -> CGDirectDisplayID? in
      if case .display(let id) = control.kind { return id }
      return nil
    }
    guard displayIDs != monitoredDisplayIDs else { return }

    brightnessChangesTask?.cancel()
    monitoredDisplayIDs = displayIDs

    guard !displayIDs.isEmpty else {
      brightnessChangesTask = nil
      return
    }

    let currentSessionID = sessionID
    let changes = displayServicesClient.brightnessChanges(displayIDs)
    brightnessChangesTask = Task { [weak self] in
      for await _ in changes {
        if Task.isCancelled { break }
        await self?.scheduleDebouncedRefresh(sessionID: currentSessionID)
      }
    }
  }

  private func scheduleDebouncedRefresh(sessionID: Int) {
    guard self.sessionID == sessionID, isActivelyMonitoring else { return }
    debounceTask?.cancel()
    let clock = continuousClock
    debounceTask = Task { [weak self] in
      do {
        try await clock.sleep(for: .LEVEL_CHANGE_DEBOUNCE)
      } catch {
        return
      }
      await self?.refresh(ifSessionMatches: sessionID)
    }
  }
}
