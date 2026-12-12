import AudioToolbox
import Foundation

nonisolated struct AudioToolboxClient: Sendable {
  struct Device: Identifiable, Hashable, Sendable {
    let id: AudioDeviceID
    let name: String
  }

  static let liveValue = Self(
    outputDevices: {
      var devicesAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDevices,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain,
      )

      var devicesSize = UInt32.zero
      guard
        AudioObjectGetPropertyDataSize(
          AudioObjectID(kAudioObjectSystemObject),
          &devicesAddress,
          0,
          nil,
          &devicesSize,
        ) == noErr
      else { return [] }

      let deviceCount = Int(devicesSize) / MemoryLayout<AudioDeviceID>.size
      var deviceIDs = [AudioDeviceID](repeating: 0, count: deviceCount)
      let deviceStatus = deviceIDs.withUnsafeMutableBytes { bytes in
        guard let baseAddress = bytes.baseAddress else { return noErr }
        return AudioObjectGetPropertyData(
          AudioObjectID(kAudioObjectSystemObject),
          &devicesAddress,
          0,
          nil,
          &devicesSize,
          baseAddress,
        )
      }
      guard deviceStatus == noErr else { return [] }

      var defaultDeviceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain,
      )
      var defaultDevice = AudioDeviceID.zero
      var defaultDeviceSize = UInt32(MemoryLayout.size(ofValue: defaultDevice))
      if
        AudioObjectGetPropertyData(
          AudioObjectID(kAudioObjectSystemObject),
          &defaultDeviceAddress,
          0,
          nil,
          &defaultDeviceSize,
          &defaultDevice,
        ) != noErr
      {
        defaultDevice = .zero
      }

      return deviceIDs.compactMap { deviceID in
        var streamConfigurationAddress = AudioObjectPropertyAddress(
          mSelector: kAudioDevicePropertyStreamConfiguration,
          mScope: kAudioDevicePropertyScopeOutput,
          mElement: kAudioObjectPropertyElementMain,
        )
        guard AudioObjectHasProperty(deviceID, &streamConfigurationAddress) else { return nil }

        var streamConfigurationSize = UInt32.zero
        guard
          AudioObjectGetPropertyDataSize(
            deviceID,
            &streamConfigurationAddress,
            0,
            nil,
            &streamConfigurationSize,
          ) == noErr,
          Int(streamConfigurationSize) >= MemoryLayout<AudioBufferList>.size
        else { return nil }

        let buffer = UnsafeMutableRawBufferPointer.allocate(
          byteCount: Int(streamConfigurationSize),
          alignment: MemoryLayout<AudioBufferList>.alignment,
        )
        defer { buffer.deallocate() }

        guard
          let baseAddress = buffer.baseAddress,
          AudioObjectGetPropertyData(
            deviceID,
            &streamConfigurationAddress,
            0,
            nil,
            &streamConfigurationSize,
            baseAddress,
          ) == noErr
        else { return nil }

        let bufferList = baseAddress.assumingMemoryBound(to: AudioBufferList.self)
        let outputBuffers = UnsafeMutableAudioBufferListPointer(bufferList)
        guard outputBuffers.contains(where: { $0.mNumberChannels > 0 }) else { return nil }

        var volumeAddress = AudioObjectPropertyAddress(
          mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
          mScope: kAudioDevicePropertyScopeOutput,
          mElement: kAudioObjectPropertyElementMain,
        )
        guard AudioObjectHasProperty(deviceID, &volumeAddress) else { return nil }

        var isSettable = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(deviceID, &volumeAddress, &isSettable) == noErr else {
          return nil
        }
        guard isSettable.boolValue else { return nil }

        var nameAddress = AudioObjectPropertyAddress(
          mSelector: kAudioObjectPropertyName,
          mScope: kAudioObjectPropertyScopeGlobal,
          mElement: kAudioObjectPropertyElementMain,
        )
        var name: Unmanaged<CFString>?
        var nameSize = UInt32(MemoryLayout.size(ofValue: name))
        guard
          AudioObjectGetPropertyData(
            deviceID,
            &nameAddress,
            0,
            nil,
            &nameSize,
            &name,
          ) == noErr,
          let name
        else { return nil }

        return Device(id: deviceID, name: name.takeRetainedValue() as String)
      }
      .sorted { lhs, rhs in
        if lhs.id == rhs.id {
          return false
        }
        if lhs.id == defaultDevice {
          return true
        }
        if rhs.id == defaultDevice {
          return false
        }
        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
      }
    },
    getVolume: { deviceID in
      var volume = Float32.zero
      var volumeSize = UInt32(MemoryLayout.size(ofValue: volume))
      var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain,
      )

      guard
        AudioObjectGetPropertyData(
          deviceID,
          &volumeAddress,
          0,
          nil,
          &volumeSize,
          &volume,
        ) == noErr
      else { return .zero }

      return volume
    },
    setVolume: { deviceID, volume in
      var clampedVolume = max(0, min(1, volume))
      let volumeSize = UInt32(MemoryLayout.size(ofValue: clampedVolume))
      var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain,
      )

      _ = AudioObjectSetPropertyData(
        deviceID,
        &volumeAddress,
        0,
        nil,
        volumeSize,
        &clampedVolume,
      )

      guard clampedVolume > .zero else { return }

      var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain,
      )
      guard AudioObjectHasProperty(deviceID, &muteAddress) else { return }

      var isSettable = DarwinBoolean(false)
      guard AudioObjectIsPropertySettable(deviceID, &muteAddress, &isSettable) == noErr else {
        return
      }
      guard isSettable.boolValue else { return }

      var isMuted = UInt32.zero
      let muteSize = UInt32(MemoryLayout.size(ofValue: isMuted))
      _ = AudioObjectSetPropertyData(
        deviceID,
        &muteAddress,
        0,
        nil,
        muteSize,
        &isMuted,
      )
    },
    isMuted: { deviceID in
      var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain,
      )
      guard AudioObjectHasProperty(deviceID, &muteAddress) else { return false }

      var isMuted = UInt32.zero
      var muteSize = UInt32(MemoryLayout.size(ofValue: isMuted))
      guard
        AudioObjectGetPropertyData(
          deviceID,
          &muteAddress,
          0,
          nil,
          &muteSize,
          &isMuted,
        ) == noErr
      else { return false }

      return isMuted != .zero
    },
    setMuted: { deviceID, muted in
      var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain,
      )
      guard AudioObjectHasProperty(deviceID, &muteAddress) else { return }

      var isSettable = DarwinBoolean(false)
      guard AudioObjectIsPropertySettable(deviceID, &muteAddress, &isSettable) == noErr else {
        return
      }
      guard isSettable.boolValue else { return }

      var isMuted: UInt32 = muted ? 1 : 0
      let muteSize = UInt32(MemoryLayout.size(ofValue: isMuted))
      _ = AudioObjectSetPropertyData(
        deviceID,
        &muteAddress,
        0,
        nil,
        muteSize,
        &isMuted,
      )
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

  var outputDevices: @Sendable () -> [Device]
  var getVolume: @Sendable (_ deviceID: AudioDeviceID) -> Float
  var setVolume: @Sendable (_ deviceID: AudioDeviceID, _ volume: Float) -> Void
  var isMuted: @Sendable (_ deviceID: AudioDeviceID) -> Bool
  var setMuted: @Sendable (_ deviceID: AudioDeviceID, _ muted: Bool) -> Void
  var observeOutputDevices: @MainActor @Sendable (@escaping @Sendable () -> Void) -> @MainActor () -> Void

}
