import AudioToolbox
import Foundation

nonisolated extension AudioToolboxClient {
  static let liveValue = Self(
    outputDevices: {
      let deviceIDs = systemDeviceIDs()
      let defaultDevice = defaultOutputDeviceID()

      return deviceIDs.compactMap { deviceID -> Device? in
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
    },
    getVolume: { deviceID in
      var volume = Float32.zero
      var volumeSize = UInt32(MemoryLayout.size(ofValue: volume))
      var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain,
      )
      guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &volumeSize, &volume) == noErr else {
        return .zero
      }
      return volume
    },
    setVolume: { deviceID, volume in
      var clampedVolume = max(0, min(1, volume))
      let volumeSize = UInt32(MemoryLayout.size(ofValue: clampedVolume))
      var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain,
      )
      _ = AudioObjectSetPropertyData(deviceID, &address, 0, nil, volumeSize, &clampedVolume)

      if clampedVolume > .zero {
        setDeviceMuted(deviceID, muted: false)
      }
    },
    isMuted: { deviceID in
      var address = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain,
      )
      guard AudioObjectHasProperty(deviceID, &address) else { return false }

      var muted = UInt32.zero
      var muteSize = UInt32(MemoryLayout.size(ofValue: muted))
      guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &muteSize, &muted) == noErr else {
        return false
      }
      return muted != .zero
    },
    setMuted: { deviceID, muted in
      setDeviceMuted(deviceID, muted: muted)
    },
    observeOutputDevices: { onChange in
      let queue = DispatchQueue.main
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
        onChange()
      }

      AudioObjectAddPropertyListenerBlock(systemObject, &devicesAddress, queue, listener)
      AudioObjectAddPropertyListenerBlock(systemObject, &defaultDeviceAddress, queue, listener)

      let devicesAddressCopy = devicesAddress
      let defaultDeviceAddressCopy = defaultDeviceAddress
      return {
        var devicesAddr = devicesAddressCopy
        var defaultDeviceAddr = defaultDeviceAddressCopy
        AudioObjectRemovePropertyListenerBlock(systemObject, &devicesAddr, queue, listener)
        AudioObjectRemovePropertyListenerBlock(systemObject, &defaultDeviceAddr, queue, listener)
      }
    },
  )

  // MARK: Private CoreAudio helpers

  private static func systemDeviceIDs() -> [AudioDeviceID] {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain,
    )
    var size = UInt32.zero
    guard
      AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr
    else { return [] }

    let count = Int(size) / MemoryLayout<AudioDeviceID>.size
    var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
    let status = deviceIDs.withUnsafeMutableBytes { bytes -> OSStatus in
      guard let baseAddress = bytes.baseAddress else { return noErr }
      return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, baseAddress)
    }
    return status == noErr ? deviceIDs : []
  }

  private static func defaultOutputDeviceID() -> AudioDeviceID {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain,
    )
    var deviceID = AudioDeviceID.zero
    var size = UInt32(MemoryLayout.size(ofValue: deviceID))
    guard
      AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID) == noErr
    else { return .zero }
    return deviceID
  }

  private static func hasOutputChannels(_ deviceID: AudioDeviceID) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyStreamConfiguration,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain,
    )
    guard AudioObjectHasProperty(deviceID, &address) else { return false }

    var size = UInt32.zero
    guard
      AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
      Int(size) >= MemoryLayout<AudioBufferList>.size
    else { return false }

    let buffer = UnsafeMutableRawBufferPointer.allocate(
      byteCount: Int(size),
      alignment: MemoryLayout<AudioBufferList>.alignment,
    )
    defer { buffer.deallocate() }

    guard
      let baseAddress = buffer.baseAddress,
      AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, baseAddress) == noErr
    else { return false }

    let bufferList = baseAddress.assumingMemoryBound(to: AudioBufferList.self)
    return UnsafeMutableAudioBufferListPointer(bufferList).contains { $0.mNumberChannels > 0 }
  }

  private static func hasSettableVolume(_ deviceID: AudioDeviceID) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain,
    )
    guard AudioObjectHasProperty(deviceID, &address) else { return false }

    var isSettable = DarwinBoolean(false)
    return AudioObjectIsPropertySettable(deviceID, &address, &isSettable) == noErr && isSettable.boolValue
  }

  private static func deviceName(_ deviceID: AudioDeviceID) -> String? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioObjectPropertyName,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain,
    )
    var name: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout.size(ofValue: name))
    guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &name) == noErr, let name else {
      return nil
    }
    return name.takeRetainedValue() as String
  }

  private static func setDeviceMuted(_ deviceID: AudioDeviceID, muted: Bool) {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyMute,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain,
    )
    guard AudioObjectHasProperty(deviceID, &address) else { return }

    var isSettable = DarwinBoolean(false)
    guard AudioObjectIsPropertySettable(deviceID, &address, &isSettable) == noErr, isSettable.boolValue else {
      return
    }

    var value: UInt32 = muted ? 1 : 0
    let size = UInt32(MemoryLayout.size(ofValue: value))
    _ = AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &value)
  }
}
