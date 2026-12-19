import AudioToolbox
import Dependencies
import DependenciesMacros
import Foundation

// MARK: - AudioObjectClient

@DependencyClient
nonisolated struct AudioObjectClient: Sendable {
  struct Device: Identifiable, Hashable, Sendable {
    let id: AudioDeviceID
    let name: String
  }

  var hasProperty: @Sendable (
    _ objectID: AudioObjectID,
    _ address: UnsafePointer<AudioObjectPropertyAddress>,
  ) -> Bool = { _, _ in false }

  var isPropertySettable: @Sendable (
    _ objectID: AudioObjectID,
    _ address: UnsafePointer<AudioObjectPropertyAddress>,
    _ isSettable: UnsafeMutablePointer<DarwinBoolean>,
  ) -> OSStatus = { _, _, _ in kAudioHardwareUnspecifiedError }

  var getPropertyDataSize: @Sendable (
    _ objectID: AudioObjectID,
    _ address: UnsafePointer<AudioObjectPropertyAddress>,
    _ outDataSize: UnsafeMutablePointer<UInt32>,
  ) -> OSStatus = { _, _, _ in kAudioHardwareUnspecifiedError }

  var getPropertyData: @Sendable (
    _ objectID: AudioObjectID,
    _ address: UnsafePointer<AudioObjectPropertyAddress>,
    _ ioDataSize: UnsafeMutablePointer<UInt32>,
    _ outData: UnsafeMutableRawPointer,
  ) -> OSStatus = { _, _, _, _ in kAudioHardwareUnspecifiedError }

  var setPropertyData: @Sendable (
    _ objectID: AudioObjectID,
    _ address: UnsafePointer<AudioObjectPropertyAddress>,
    _ inDataSize: UInt32,
    _ inData: UnsafeRawPointer,
  ) -> OSStatus = { _, _, _, _ in kAudioHardwareUnspecifiedError }

  var outputDeviceChanges: @Sendable () -> AsyncStream<Void> = { .never }
  var volumeAndMuteChanges: @Sendable (_ deviceIDs: [AudioDeviceID]) -> AsyncStream<Void> = { _ in .never }

  // MARK: Domain helpers built on raw CoreAudio primitives

  func outputDevices() -> [Device] {
    var devicesAddress = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain,
    )

    var devicesSize = UInt32.zero
    guard
      getPropertyDataSize(
        objectID: AudioObjectID(kAudioObjectSystemObject),
        address: &devicesAddress,
        outDataSize: &devicesSize,
      ) == noErr
    else { return [] }

    let deviceCount = Int(devicesSize) / MemoryLayout<AudioDeviceID>.size
    var deviceIDs = [AudioDeviceID](repeating: 0, count: deviceCount)
    let deviceStatus = deviceIDs.withUnsafeMutableBytes { bytes -> OSStatus in
      guard let baseAddress = bytes.baseAddress else { return noErr }
      return getPropertyData(
        objectID: AudioObjectID(kAudioObjectSystemObject),
        address: &devicesAddress,
        ioDataSize: &devicesSize,
        outData: baseAddress,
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
    if
      getPropertyData(
        objectID: AudioObjectID(kAudioObjectSystemObject),
        address: &defaultDeviceAddress,
        ioDataSize: &defaultDeviceSize,
        outData: &defaultDevice,
      ) != noErr
    {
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

  func volume(for deviceID: AudioDeviceID) -> Float {
    var volume = Float32.zero
    var volumeSize = UInt32(MemoryLayout.size(ofValue: volume))
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain,
    )
    guard
      getPropertyData(objectID: deviceID, address: &address, ioDataSize: &volumeSize, outData: &volume) == noErr
    else { return .zero }
    return volume
  }

  func setVolume(_ volume: Float, for deviceID: AudioDeviceID) {
    var clampedVolume = max(0, min(1, volume))
    let volumeSize = UInt32(MemoryLayout.size(ofValue: clampedVolume))
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain,
    )
    _ = setPropertyData(objectID: deviceID, address: &address, inDataSize: volumeSize, inData: &clampedVolume)

    if clampedVolume > .zero {
      setMuted(false, for: deviceID)
    }
  }

  func isMuted(_ deviceID: AudioDeviceID) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyMute,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain,
    )
    guard hasProperty(objectID: deviceID, address: &address) else { return false }

    var muted = UInt32.zero
    var muteSize = UInt32(MemoryLayout.size(ofValue: muted))
    guard
      getPropertyData(objectID: deviceID, address: &address, ioDataSize: &muteSize, outData: &muted) == noErr
    else { return false }
    return muted != .zero
  }

  func setMuted(_ muted: Bool, for deviceID: AudioDeviceID) {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyMute,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain,
    )
    guard hasProperty(objectID: deviceID, address: &address) else { return }

    var isSettable = DarwinBoolean(false)
    guard
      isPropertySettable(objectID: deviceID, address: &address, isSettable: &isSettable) == noErr,
      isSettable.boolValue
    else {
      return
    }

    var value: UInt32 = muted ? 1 : 0
    let size = UInt32(MemoryLayout.size(ofValue: value))
    _ = setPropertyData(objectID: deviceID, address: &address, inDataSize: size, inData: &value)
  }

  // MARK: Private helpers

  private func hasOutputChannels(_ deviceID: AudioDeviceID) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyStreamConfiguration,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain,
    )
    guard hasProperty(objectID: deviceID, address: &address) else { return false }

    var size = UInt32.zero
    guard
      getPropertyDataSize(objectID: deviceID, address: &address, outDataSize: &size) == noErr,
      Int(size) >= MemoryLayout<AudioBufferList>.size
    else { return false }

    let buffer = UnsafeMutableRawBufferPointer.allocate(
      byteCount: Int(size),
      alignment: MemoryLayout<AudioBufferList>.alignment,
    )
    defer { buffer.deallocate() }

    guard
      let baseAddress = buffer.baseAddress,
      getPropertyData(objectID: deviceID, address: &address, ioDataSize: &size, outData: baseAddress) == noErr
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
    guard hasProperty(objectID: deviceID, address: &address) else { return false }

    var isSettable = DarwinBoolean(false)
    return isPropertySettable(objectID: deviceID, address: &address, isSettable: &isSettable) == noErr && isSettable.boolValue
  }

  private func deviceName(_ deviceID: AudioDeviceID) -> String? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioObjectPropertyName,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain,
    )
    var name: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout.size(ofValue: name))
    guard
      getPropertyData(objectID: deviceID, address: &address, ioDataSize: &size, outData: &name) == noErr,
      let name
    else {
      return nil
    }
    return name.takeRetainedValue() as String
  }
}

// MARK: DependencyKey

extension AudioObjectClient: DependencyKey {
  static let liveValue = Self(
    hasProperty: { AudioObjectHasProperty($0, $1) },
    isPropertySettable: { AudioObjectIsPropertySettable($0, $1, $2) },
    getPropertyDataSize: { AudioObjectGetPropertyDataSize($0, $1, 0, nil, $2) },
    getPropertyData: { AudioObjectGetPropertyData($0, $1, 0, nil, $2, $3) },
    setPropertyData: { AudioObjectSetPropertyData($0, $1, 0, nil, $2, $3) },
    outputDeviceChanges: {
      AsyncStream { continuation in
        let queue = DispatchQueue(label: "com.roeybiran.knobby.audio-listener")
        let systemObject = AudioObjectID(kAudioObjectSystemObject)
        var devicesAddress = AudioObjectPropertyAddress(
          mSelector: kAudioHardwarePropertyDevices,
          mScope: kAudioObjectPropertyScopeGlobal,
          mElement: kAudioObjectPropertyElementMain,
        )
        var defaultDeviceAddress = AudioObjectPropertyAddress(
          mSelector: kAudioHardwarePropertyDefaultOutputDevice,
          mScope: kAudioObjectPropertyScopeGlobal,
          mElement: kAudioObjectPropertyElementMain,
        )
        let listener: AudioObjectPropertyListenerBlock = { _, _ in
          continuation.yield()
        }
        AudioObjectAddPropertyListenerBlock(systemObject, &devicesAddress, queue, listener)
        AudioObjectAddPropertyListenerBlock(systemObject, &defaultDeviceAddress, queue, listener)

        let devicesAddrCopy = devicesAddress
        let defaultAddrCopy = defaultDeviceAddress
        nonisolated(unsafe) let listenerBox = listener
        continuation.onTermination = { _ in
          var devicesAddr = devicesAddrCopy
          var defaultAddr = defaultAddrCopy
          AudioObjectRemovePropertyListenerBlock(systemObject, &devicesAddr, queue, listenerBox)
          AudioObjectRemovePropertyListenerBlock(systemObject, &defaultAddr, queue, listenerBox)
        }
      }
    },
    volumeAndMuteChanges: { deviceIDs in
      guard !deviceIDs.isEmpty else { return .never }
      return AsyncStream { continuation in
        let queue = DispatchQueue(label: "com.roeybiran.knobby.audio-level-listener")
        var volumeAddress = AudioObjectPropertyAddress(
          mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
          mScope: kAudioDevicePropertyScopeOutput,
          mElement: kAudioObjectPropertyElementMain,
        )
        var muteAddress = AudioObjectPropertyAddress(
          mSelector: kAudioDevicePropertyMute,
          mScope: kAudioDevicePropertyScopeOutput,
          mElement: kAudioObjectPropertyElementMain,
        )
        let listener: AudioObjectPropertyListenerBlock = { _, _ in
          continuation.yield()
        }

        for deviceID in deviceIDs {
          AudioObjectAddPropertyListenerBlock(deviceID, &volumeAddress, queue, listener)
          AudioObjectAddPropertyListenerBlock(deviceID, &muteAddress, queue, listener)
        }

        let volumeAddrCopy = volumeAddress
        let muteAddrCopy = muteAddress
        nonisolated(unsafe) let listenerBox = listener
        continuation.onTermination = { _ in
          var volumeAddr = volumeAddrCopy
          var muteAddr = muteAddrCopy
          for deviceID in deviceIDs {
            AudioObjectRemovePropertyListenerBlock(deviceID, &volumeAddr, queue, listenerBox)
            AudioObjectRemovePropertyListenerBlock(deviceID, &muteAddr, queue, listenerBox)
          }
        }
      }
    },
  )

  static let testValue = Self()
}

extension DependencyValues {
  nonisolated var audioObjectClient: AudioObjectClient {
    get { self[AudioObjectClient.self] }
    set { self[AudioObjectClient.self] = newValue }
  }
}
