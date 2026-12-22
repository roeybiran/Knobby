import Foundation

actor ControlsService {
  private let audioService: AudioService
  private let displayService: DisplayService

  private struct State {
    var audioControls = [DeviceControl]()
    var displayControls = [DeviceControl]()
    var lastEmittedSnapshot: ControlsSnapshot?
  }

  private var state = State()
  private var sessionID = 0
  private var streamTasks = [Task<Void, Never>]()
  private var continuation: AsyncStream<ControlsSnapshot>.Continuation?

  init(
    audioService: AudioService = AudioService(),
    displayService: DisplayService = DisplayService(),
  ) {
    self.audioService = audioService
    self.displayService = displayService
  }

  deinit {
    for task in streamTasks {
      task.cancel()
    }
  }

  func start() async -> AsyncStream<ControlsSnapshot> {
    await stop()
    state = State()
    sessionID += 1
    let currentSessionID = sessionID

    let (stream, continuation) = AsyncStream.makeStream(of: ControlsSnapshot.self)
    self.continuation = continuation

    let audioUpdates = await audioService.start()
    guard self.sessionID == currentSessionID else {
      continuation.finish()
      return stream
    }

    let displayUpdates = await displayService.start()
    guard self.sessionID == currentSessionID else {
      continuation.finish()
      return stream
    }

    let audioTask = Task { [weak self] in
      for await controls in audioUpdates {
        if Task.isCancelled { break }
        await self?.updateAudioControls(controls, sessionID: currentSessionID)
      }
    }

    let displayTask = Task { [weak self] in
      for await controls in displayUpdates {
        if Task.isCancelled { break }
        await self?.updateDisplayControls(controls, sessionID: currentSessionID)
      }
    }

    streamTasks = [audioTask, displayTask]

    let capturedTasks = streamTasks
    continuation.onTermination = { [weak self] _ in
      for task in capturedTasks {
        task.cancel()
      }
      Task {
        await self?.stop(ifSessionMatches: currentSessionID)
      }
    }

    return stream
  }

  func stop(ifSessionMatches sessionID: Int? = nil) async {
    if let sessionID, self.sessionID != sessionID { return }
    for task in streamTasks {
      task.cancel()
    }
    streamTasks = []
    await audioService.stop()
    await displayService.stop()
    let oldContinuation = continuation
    continuation = nil
    oldContinuation?.finish()
  }

  func setActiveMonitoring(_ active: Bool) async {
    await audioService.setActiveMonitoring(active)
    await displayService.setActiveMonitoring(active)
  }

  func refresh() async {
    await audioService.refresh()
    await displayService.refresh()
  }

  func performCommand(_ command: ControlsCommand) async {
    switch command {
    case .setVolume(let deviceID, let value):
      await audioService.setVolume(value, for: deviceID)
    case .setMuted(let deviceID, let muted):
      await audioService.setMuted(muted, for: deviceID)
    case .setBrightness(let displayID, let value):
      await displayService.setBrightness(value, for: displayID)
    }
  }

  private func updateAudioControls(_ controls: [DeviceControl], sessionID: Int) {
    guard self.sessionID == sessionID else { return }
    state.audioControls = controls
    emitSnapshotIfChanged()
  }

  private func updateDisplayControls(_ controls: [DeviceControl], sessionID: Int) {
    guard self.sessionID == sessionID else { return }
    state.displayControls = controls
    emitSnapshotIfChanged()
  }

  private func emitSnapshotIfChanged() {
    let snapshot = ControlsSnapshot(controls: state.audioControls + state.displayControls)
    guard snapshot != state.lastEmittedSnapshot else { return }
    state.lastEmittedSnapshot = snapshot
    continuation?.yield(snapshot)
  }
}
