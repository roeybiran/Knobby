import AppKit
import CoreGraphics
import Dependencies
import Foundation
import RBKit

actor DisplayService {

  // MARK: Lifecycle

  init() { }

  deinit {
    screenChangesTask?.cancel()
    brightnessChangesTask?.cancel()
    debounceTask?.cancel()
  }

  // MARK: Internal

  func start() async -> AsyncStream<[DeviceControl]> {
    stop()
    controls = []
    hasEmittedInitial = false
    monitoredDisplayIDs = []
    sessionID += 1
    let currentSessionID = sessionID

    let (stream, continuation) = AsyncStream.makeStream(of: [DeviceControl].self)
    self.continuation = continuation

    await refresh(ifSessionMatches: currentSessionID)

    guard sessionID == currentSessionID else {
      continuation.finish()
      return stream
    }

    let notificationCenter = notificationCenter
    let task = Task { [weak self] in
      for await _ in notificationCenter.notifications(named: NSApplication.didChangeScreenParametersNotification) {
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
    monitoredDisplayIDs = []
    let oldContinuation = continuation
    continuation = nil
    oldContinuation?.finish()
  }

  func refresh(ifSessionMatches sessionID: Int? = nil) async {
    let targetSessionID = sessionID ?? self.sessionID
    guard self.sessionID == targetSessionID else { return }
    debounceTask?.cancel()
    debounceTask = nil

    let screenClient = screenClient
    let screens = await MainActor.run { screenClient.screens() }
    guard self.sessionID == targetSessionID else { return }

    var seenIDs = Set<CGDirectDisplayID>()
    let fetched = screens.compactMap { screen -> DeviceControl? in
      guard let displayID = screen.id else { return nil }
      guard seenIDs.insert(displayID).inserted else { return nil }
      guard let brightness = brightness(for: displayID) else { return nil }
      return DeviceControl(
        kind: .display(displayID),
        deviceName: screen.localizedName,
        currentValue: brightness,
      )
    }

    if !hasEmittedInitial || fetched != controls {
      hasEmittedInitial = true
      controls = fetched
      continuation?.yield(fetched)
    }

    syncBrightnessSubscription()
  }

  func setBrightness(_ value: Float, for displayID: CGDirectDisplayID) {
    debounceTask?.cancel()
    debounceTask = nil

    let clamped = max(0, min(1, value))
    if let index = controls.firstIndex(where: { $0.kind == .display(displayID) }) {
      controls[index].currentValue = clamped
    }
    _ = displayServicesClient.setBrightness(displayID, clamped)
  }

  // MARK: Private

  private final class ObserverBox: Sendable {

    // MARK: Lifecycle

    init(_ onChange: @escaping @Sendable () -> Void) {
      self.onChange = onChange
    }

    // MARK: Internal

    let onChange: @Sendable () -> Void

  }

  @Dependency(\.continuousClock) private var continuousClock
  @Dependency(\.displayServicesClient) private var displayServicesClient
  @Dependency(\.notificationCenter) private var notificationCenter
  @Dependency(\.screenClient) private var screenClient

  private var controls = [DeviceControl]()
  private var hasEmittedInitial = false
  private var monitoredDisplayIDs = [CGDirectDisplayID]()
  private var sessionID = 0
  private var screenChangesTask: Task<Void, Never>?
  private var brightnessChangesTask: Task<Void, Never>?
  private var debounceTask: Task<Void, Never>?
  private var continuation: AsyncStream<[DeviceControl]>.Continuation?

  private func brightness(for displayID: CGDirectDisplayID) -> Float? {
    var value = Float.zero
    guard displayServicesClient.getBrightness(displayID, &value) == 0 else { return nil }
    return value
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
    let changes = makeBrightnessChangesStream(for: displayIDs)
    brightnessChangesTask = Task { [weak self] in
      for await _ in changes {
        if Task.isCancelled { break }
        await self?.scheduleDebouncedRefresh(sessionID: currentSessionID)
      }
    }
  }

  private func makeBrightnessChangesStream(for displayIDs: [CGDirectDisplayID]) -> AsyncStream<Void> {
    let client = displayServicesClient
    return AsyncStream { continuation in
      let box = ObserverBox {
        continuation.yield()
      }
      nonisolated(unsafe) let observerPointer = Unmanaged.passRetained(box).toOpaque()

      let callback: DisplayServicesClient.BrightnessCallback = { observer, _ in
        guard let observer else { return }
        Unmanaged<ObserverBox>.fromOpaque(observer).takeUnretainedValue().onChange()
      }

      for displayID in displayIDs {
        _ = client.registerForBrightnessChangeNotifications(displayID, observerPointer, callback)
      }

      continuation.onTermination = { _ in
        for displayID in displayIDs {
          _ = client.unregisterForBrightnessChangeNotifications(displayID, observerPointer)
        }
        DispatchQueue.main.async {
          Unmanaged<ObserverBox>.fromOpaque(observerPointer).release()
        }
      }
    }
  }

  private func scheduleDebouncedRefresh(sessionID: Int) {
    guard self.sessionID == sessionID else { return }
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
