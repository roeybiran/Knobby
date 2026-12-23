import AudioToolbox
import Dependencies
import Foundation

actor AudioService {

  // MARK: Lifecycle

  init() { }

  deinit {
    deviceChangesTask?.cancel()
    levelChangesTask?.cancel()
    debounceTask?.cancel()
  }

  // MARK: Internal

  func start() -> AsyncStream<[DeviceControl]> {
    stop()
    controls = []
    hasEmittedInitial = false
    monitoredDeviceIDs = []
    sessionID += 1
    let currentSessionID = sessionID

    let (stream, continuation) = AsyncStream.makeStream(of: [DeviceControl].self)
    self.continuation = continuation

    refresh(ifSessionMatches: currentSessionID)

    let systemObject = AudioObjectID(kAudioObjectSystemObject)
    let changes = audioObjectClient.propertyChanges([
      (
        systemObject,
        AudioObjectPropertyAddress(
          mSelector: kAudioHardwarePropertyDevices,
          mScope: kAudioObjectPropertyScopeGlobal,
          mElement: kAudioObjectPropertyElementMain,
        ),
      ),
      (
        systemObject,
        AudioObjectPropertyAddress(
          mSelector: kAudioHardwarePropertyDefaultOutputDevice,
          mScope: kAudioObjectPropertyScopeGlobal,
          mElement: kAudioObjectPropertyElementMain,
        ),
      ),
    ])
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
    monitoredDeviceIDs = []
    let oldContinuation = continuation
    continuation = nil
    oldContinuation?.finish()
  }

  func refresh(ifSessionMatches sessionID: Int? = nil) {
    if let sessionID, self.sessionID != sessionID { return }
    debounceTask?.cancel()
    debounceTask = nil

    let fetched = outputDevices().map { device in
      DeviceControl(
        kind: .audioOutput(device.id),
        deviceName: device.name,
        currentValue: volume(for: device.id),
        isMuted: isMuted(device.id),
      )
    }

    if !hasEmittedInitial || fetched != controls {
      hasEmittedInitial = true
      controls = fetched
      continuation?.yield(fetched)
    }

    syncLevelSubscription()
  }

  func setVolume(_ value: Float, for deviceID: AudioDeviceID) {
    debounceTask?.cancel()
    debounceTask = nil

    var clamped = max(0, min(1, value))
    if let index = controls.firstIndex(where: { $0.kind == .audioOutput(deviceID) }) {
      controls[index].currentValue = clamped
      if clamped > .zero {
        controls[index].isMuted = false
      }
    }

    let volumeSize = UInt32(MemoryLayout.size(ofValue: clamped))
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain,
    )
    _ = audioObjectClient.setPropertyData(deviceID, &address, volumeSize, &clamped)

    if clamped > .zero {
      writeMuted(false, for: deviceID)
    }
  }

  func setMuted(_ muted: Bool, for deviceID: AudioDeviceID) {
    debounceTask?.cancel()
    debounceTask = nil

    if let index = controls.firstIndex(where: { $0.kind == .audioOutput(deviceID) }) {
      controls[index].isMuted = muted
    }
    writeMuted(muted, for: deviceID)
  }

  // MARK: Private

  private struct Device {
    let id: AudioDeviceID
    let name: String
  }

  @Dependency(\.audioObjectClient) private var audioObjectClient
  @Dependency(\.continuousClock) private var continuousClock

  private var controls = [DeviceControl]()
  private var hasEmittedInitial = false
  private var monitoredDeviceIDs = [AudioDeviceID]()
  private var sessionID = 0
  private var deviceChangesTask: Task<Void, Never>?
  private var levelChangesTask: Task<Void, Never>?
  private var debounceTask: Task<Void, Never>?
  private var continuation: AsyncStream<[DeviceControl]>.Continuation?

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
    let volumeAddress = AudioObjectPropertyAddress(
      mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain,
    )
    let muteAddress = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyMute,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain,
    )
    let targets = deviceIDs.flatMap { [(objectID: $0, volumeAddress), (objectID: $0, muteAddress)] }
    let changes = audioObjectClient.propertyChanges(targets)
    levelChangesTask = Task { [weak self] in
      for await _ in changes {
        if Task.isCancelled { break }
        await self?.scheduleDebouncedRefresh(sessionID: currentSessionID)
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

  private func outputDevices() -> [Device] {
    var devicesAddress = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain,
    )

    var devicesSize = UInt32.zero
    guard
      audioObjectClient.getPropertyDataSize(
        AudioObjectID(kAudioObjectSystemObject),
        &devicesAddress,
        &devicesSize,
      ) == noErr
    else { return [] }

    let deviceCount = Int(devicesSize) / MemoryLayout<AudioDeviceID>.size
    var deviceIDs = [AudioDeviceID](repeating: 0, count: deviceCount)
    let deviceStatus = deviceIDs.withUnsafeMutableBytes { bytes -> OSStatus in
      guard let baseAddress = bytes.baseAddress else { return noErr }
      return audioObjectClient.getPropertyData(
        AudioObjectID(kAudioObjectSystemObject),
        &devicesAddress,
        &devicesSize,
        baseAddress,
      )
    }
    guard deviceStatus == noErr else { return [] }
    let actualCount = min(deviceCount, Int(devicesSize) / MemoryLayout<AudioDeviceID>.size)

    var defaultDeviceAddress = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain,
    )
    var defaultDevice = AudioDeviceID.zero
    var defaultDeviceSize = UInt32(MemoryLayout.size(ofValue: defaultDevice))
    if audioObjectClient.getPropertyData(
      AudioObjectID(kAudioObjectSystemObject),
      &defaultDeviceAddress,
      &defaultDeviceSize,
      &defaultDevice,
    ) != noErr {
      defaultDevice = .zero
    }

    return deviceIDs.prefix(actualCount).compactMap { deviceID -> Device? in
      guard hasOutputChannels(deviceID), hasSettableVolume(deviceID), let name = deviceName(deviceID) else {
        return nil
      }
      return Device(id: deviceID, name: name)
    }
    .sorted { lhs, rhs in
      if lhs.id == rhs.id { return false }
      if lhs.id == defaultDevice { return true }
      if rhs.id == defaultDevice { return false }
      return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }
  }

  private func volume(for deviceID: AudioDeviceID) -> Float {
    var volume = Float32.zero
    var volumeSize = UInt32(MemoryLayout.size(ofValue: volume))
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain,
    )
    guard audioObjectClient.getPropertyData(deviceID, &address, &volumeSize, &volume) == noErr else {
      return .zero
    }
    return volume
  }

  private func isMuted(_ deviceID: AudioDeviceID) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyMute,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain,
    )
    guard audioObjectClient.hasProperty(deviceID, &address) else { return false }

    var muted = UInt32.zero
    var muteSize = UInt32(MemoryLayout.size(ofValue: muted))
    guard audioObjectClient.getPropertyData(deviceID, &address, &muteSize, &muted) == noErr else {
      return false
    }
    return muted != .zero
  }

  private func writeMuted(_ muted: Bool, for deviceID: AudioDeviceID) {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyMute,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain,
    )
    guard audioObjectClient.hasProperty(deviceID, &address) else { return }

    var isSettable = DarwinBoolean(false)
    guard
      audioObjectClient.isPropertySettable(deviceID, &address, &isSettable) == noErr,
      isSettable.boolValue
    else { return }

    var value: UInt32 = muted ? 1 : 0
    let size = UInt32(MemoryLayout.size(ofValue: value))
    _ = audioObjectClient.setPropertyData(deviceID, &address, size, &value)
  }

  private func hasOutputChannels(_ deviceID: AudioDeviceID) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyStreamConfiguration,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain,
    )
    guard audioObjectClient.hasProperty(deviceID, &address) else { return false }

    var size = UInt32.zero
    guard
      audioObjectClient.getPropertyDataSize(deviceID, &address, &size) == noErr,
      Int(size) >= MemoryLayout<AudioBufferList>.size
    else { return false }

    let buffer = UnsafeMutableRawBufferPointer.allocate(
      byteCount: Int(size),
      alignment: MemoryLayout<AudioBufferList>.alignment,
    )
    defer { buffer.deallocate() }

    guard
      let baseAddress = buffer.baseAddress,
      audioObjectClient.getPropertyData(deviceID, &address, &size, baseAddress) == noErr
    else { return false }

    let bufferList = baseAddress.assumingMemoryBound(to: AudioBufferList.self)
    return UnsafeMutableAudioBufferListPointer(bufferList).contains { $0.mNumberChannels > 0 }
  }

  private func hasSettableVolume(_ deviceID: AudioDeviceID) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain,
    )
    guard audioObjectClient.hasProperty(deviceID, &address) else { return false }

    var isSettable = DarwinBoolean(false)
    return audioObjectClient.isPropertySettable(deviceID, &address, &isSettable) == noErr && isSettable.boolValue
  }

  private func deviceName(_ deviceID: AudioDeviceID) -> String? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioObjectPropertyName,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain,
    )
    var name: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout.size(ofValue: name))
    guard audioObjectClient.getPropertyData(deviceID, &address, &size, &name) == noErr, let name else {
      return nil
    }
    return name.takeRetainedValue() as String
  }
}
