import AudioToolbox
import Dependencies
import Foundation

actor AudioService {
  @Dependency(\.audioObjectClient) private var audioObjectClient
  @Dependency(\.continuousClock) private var continuousClock

  private var controls = [DeviceControl]()
  private var hasEmittedInitial = false
  private var isActivelyMonitoring = false
  private var monitoredDeviceIDs = [AudioDeviceID]()
  private var sessionID = 0
  private var deviceChangesTask: Task<Void, Never>?
  private var levelChangesTask: Task<Void, Never>?
  private var debounceTask: Task<Void, Never>?
  private var continuation: AsyncStream<[DeviceControl]>.Continuation?

  init() { }

  deinit {
    deviceChangesTask?.cancel()
    levelChangesTask?.cancel()
    debounceTask?.cancel()
  }

  func start() -> AsyncStream<[DeviceControl]> {
    stop()
    controls = []
    hasEmittedInitial = false
    isActivelyMonitoring = false
    monitoredDeviceIDs = []
    sessionID += 1
    let currentSessionID = sessionID

    let (stream, continuation) = AsyncStream.makeStream(of: [DeviceControl].self)
    self.continuation = continuation

    refresh(ifSessionMatches: currentSessionID)

    let changes = audioObjectClient.outputDeviceChanges()
    let task = Task { [weak self] in
      for await _ in changes {
        if Task.isCancelled { break }
        await self?.refresh(ifSessionMatches: currentSessionID)
      }
    }
    deviceChangesTask = task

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
    deviceChangesTask?.cancel()
    deviceChangesTask = nil
    levelChangesTask?.cancel()
    levelChangesTask = nil
    debounceTask?.cancel()
    debounceTask = nil
    isActivelyMonitoring = false
    monitoredDeviceIDs = []
    let oldContinuation = continuation
    continuation = nil
    oldContinuation?.finish()
  }

  func setActiveMonitoring(_ active: Bool) {
    isActivelyMonitoring = active
    if active {
      syncLevelSubscription()
    } else {
      levelChangesTask?.cancel()
      levelChangesTask = nil
      debounceTask?.cancel()
      debounceTask = nil
      monitoredDeviceIDs = []
    }
  }

  func refresh(ifSessionMatches sessionID: Int? = nil) {
    if let sessionID, self.sessionID != sessionID { return }
    debounceTask?.cancel()
    debounceTask = nil

    let fetched = audioObjectClient.outputDevices().map { device in
      DeviceControl(
        kind: .audioOutput(device.id),
        deviceName: device.name,
        currentValue: audioObjectClient.volume(for: device.id),
        isMuted: audioObjectClient.isMuted(device.id),
      )
    }

    if !hasEmittedInitial || fetched != controls {
      hasEmittedInitial = true
      controls = fetched
      continuation?.yield(fetched)
    }

    if isActivelyMonitoring {
      syncLevelSubscription()
    }
  }

  func setVolume(_ value: Float, for deviceID: AudioDeviceID) {
    debounceTask?.cancel()
    debounceTask = nil

    let clamped = max(0, min(1, value))
    if let index = controls.firstIndex(where: { $0.kind == .audioOutput(deviceID) }) {
      controls[index].currentValue = clamped
      if clamped > .zero {
        controls[index].isMuted = false
      }
    }
    audioObjectClient.setVolume(clamped, for: deviceID)
  }

  func setMuted(_ muted: Bool, for deviceID: AudioDeviceID) {
    debounceTask?.cancel()
    debounceTask = nil

    if let index = controls.firstIndex(where: { $0.kind == .audioOutput(deviceID) }) {
      controls[index].isMuted = muted
    }
    audioObjectClient.setMuted(muted, for: deviceID)
  }

  private func syncLevelSubscription() {
    let deviceIDs = controls.compactMap { control -> AudioDeviceID? in
      if case .audioOutput(let id) = control.kind { return id }
      return nil
    }
    guard deviceIDs != monitoredDeviceIDs else { return }

    levelChangesTask?.cancel()
    monitoredDeviceIDs = deviceIDs

    guard !deviceIDs.isEmpty else {
      levelChangesTask = nil
      return
    }

    let currentSessionID = sessionID
    let changes = audioObjectClient.volumeAndMuteChanges(deviceIDs)
    levelChangesTask = Task { [weak self] in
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
