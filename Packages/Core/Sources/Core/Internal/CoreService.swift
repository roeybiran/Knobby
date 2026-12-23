import Foundation

actor CoreService {

  // MARK: Lifecycle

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

  // MARK: Internal

  func start() async -> AsyncStream<CoreSnapshot> {
    await stop()
    state = State()
    sessionID += 1
    let currentSessionID = sessionID

    let (stream, continuation) = AsyncStream.makeStream(of: CoreSnapshot.self)
    self.continuation = continuation

    let audioUpdates = await audioService.start()
    guard sessionID == currentSessionID else {
      continuation.finish()
      return stream
    }

    let displayUpdates = await displayService.start()
    guard sessionID == currentSessionID else {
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

  func performCommand(_ command: CoreCommand) async {
    switch command {
    case .setVolume(let deviceID, let value):
      await audioService.setVolume(value, for: deviceID)
    case .setMuted(let deviceID, let muted):
      await audioService.setMuted(muted, for: deviceID)
    case .setBrightness(let displayID, let value):
      await displayService.setBrightness(value, for: displayID)
    }
  }

  // MARK: Private

  private struct State {
    var audioControls = [DeviceControl]()
    var displayControls = [DeviceControl]()
    var lastEmittedSnapshot: CoreSnapshot?
  }

  private let audioService: AudioService
  private let displayService: DisplayService

  private var state = State()
  private var sessionID = 0
  private var streamTasks = [Task<Void, Never>]()
  private var continuation: AsyncStream<CoreSnapshot>.Continuation?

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
    let snapshot = CoreSnapshot(controls: state.audioControls + state.displayControls)
    guard snapshot != state.lastEmittedSnapshot else { return }
    state.lastEmittedSnapshot = snapshot
    continuation?.yield(snapshot)
  }
}
