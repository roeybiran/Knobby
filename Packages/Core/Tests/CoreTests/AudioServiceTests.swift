import AudioToolbox
import Clocks
import Dependencies
import Foundation
import Synchronization
import Testing

@testable import Core

@Suite("AudioService")
struct AudioServiceTests {

  // MARK: Internal

  @Test
  func `Emits sorted output devices and responds to device changes and volume/mute commands`() async {
    let volumes = LockIsolated<[AudioDeviceID: Float]>([1: 0.4, 2: 0.8])
    let mutes = LockIsolated<[AudioDeviceID: Bool]>([1: false, 2: true])
    let (deviceChanges, deviceChangesContinuation) = AsyncStream<Void>.makeStream()
    let (levelChanges, levelChangesContinuation) = AsyncStream<Void>.makeStream()
    let monitoredIDs = Mutex<[[AudioDeviceID]]>([])
    let clock = TestClock()

    let service = withDependencies {
      $0.continuousClock = clock
      $0.audioObjectClient = Self.makeMockAudioClient(
        devices: [
          (id: 1, name: "Zulu Speakers"),
          (id: 2, name: "Alpha Headphones"),
        ],
        defaultDeviceID: 1,
        volumes: volumes,
        mutes: mutes,
        deviceChanges: deviceChanges,
        levelChanges: { ids in
          monitoredIDs.withLock { $0.append(ids) }
          return levelChanges
        },
      )
    } operation: {
      AudioService()
    }

    let stream = await service.start()
    var iterator = stream.makeAsyncIterator()

    let initial = await iterator.next()
    #expect(initial == [
      DeviceControl(kind: .audioOutput(1), deviceName: "Zulu Speakers", currentValue: 0.4, isMuted: false),
      DeviceControl(kind: .audioOutput(2), deviceName: "Alpha Headphones", currentValue: 0.8, isMuted: true),
    ])
    #expect(monitoredIDs.withLock { $0 } == [[1, 2]])

    await service.setVolume(0.9, for: 2)
    #expect(volumes.value[2] == 0.9)
    #expect(mutes.value[2] == false)

    volumes.withValue { $0[1] = 0.65 }
    levelChangesContinuation.yield()
    await clock.advance(by: .milliseconds(50))

    let afterLevelChange = await iterator.next()
    #expect(afterLevelChange?.first(where: { $0.kind == .audioOutput(1) })?.currentValue == 0.65)

    mutes.withValue { $0[1] = true }
    deviceChangesContinuation.yield()

    let afterDeviceChange = await iterator.next()
    #expect(afterDeviceChange?.first(where: { $0.kind == .audioOutput(1) })?.isMuted == true)

    await service.stop()
  }

  // MARK: Private

  private static func makeMockAudioClient(
    devices: [(id: AudioDeviceID, name: String)],
    defaultDeviceID: AudioDeviceID,
    volumes: LockIsolated<[AudioDeviceID: Float]>,
    mutes: LockIsolated<[AudioDeviceID: Bool]>,
    deviceChanges: AsyncStream<Void>,
    levelChanges: @escaping @Sendable ([AudioDeviceID]) -> AsyncStream<Void>,
  ) -> AudioObjectClient {
    let deviceIDs = devices.map(\.id)
    let namesByID = Dictionary(uniqueKeysWithValues: devices.map { ($0.id, $0.name) })

    return AudioObjectClient(
      hasProperty: { _, address in
        switch address.pointee.mSelector {
        case kAudioDevicePropertyStreamConfiguration,
             kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
             kAudioDevicePropertyMute:
          true
        default:
          false
        }
      },
      isPropertySettable: { _, address, outSettable in
        switch address.pointee.mSelector {
        case kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
             kAudioDevicePropertyMute:
          outSettable.pointee = DarwinBoolean(true)
          return noErr

        default:
          return kAudioHardwareUnspecifiedError
        }
      },
      getPropertyDataSize: { _, address, outSize in
        switch address.pointee.mSelector {
        case kAudioHardwarePropertyDevices:
          outSize.pointee = UInt32(deviceIDs.count * MemoryLayout<AudioDeviceID>.size)
          return noErr

        case kAudioDevicePropertyStreamConfiguration:
          outSize.pointee = UInt32(MemoryLayout<AudioBufferList>.size)
          return noErr

        default:
          return kAudioHardwareUnspecifiedError
        }
      },
      getPropertyData: { objectID, address, ioSize, outData in
        switch address.pointee.mSelector {
        case kAudioHardwarePropertyDevices:
          deviceIDs.withUnsafeBytes { bytes in
            if let src = bytes.baseAddress {
              outData.copyMemory(from: src, byteCount: bytes.count)
            }
          }
          ioSize.pointee = UInt32(deviceIDs.count * MemoryLayout<AudioDeviceID>.size)
          return noErr

        case kAudioHardwarePropertyDefaultOutputDevice:
          outData.assumingMemoryBound(to: AudioDeviceID.self).pointee = defaultDeviceID
          return noErr

        case kAudioDevicePropertyStreamConfiguration:
          var list = AudioBufferList(
            mNumberBuffers: 1,
            mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: 0, mData: nil),
          )
          withUnsafeBytes(of: &list) { bytes in
            if let src = bytes.baseAddress {
              outData.copyMemory(from: src, byteCount: bytes.count)
            }
          }
          return noErr

        case kAudioObjectPropertyName:
          guard let name = namesByID[objectID] else { return kAudioHardwareUnspecifiedError }
          let cfName = name as CFString
          outData.assumingMemoryBound(to: Unmanaged<CFString>?.self).pointee = Unmanaged.passRetained(cfName)
          return noErr

        case kAudioHardwareServiceDeviceProperty_VirtualMainVolume:
          outData.assumingMemoryBound(to: Float32.self).pointee = volumes.value[objectID] ?? 0
          return noErr

        case kAudioDevicePropertyMute:
          let muted = mutes.value[objectID] ?? false
          outData.assumingMemoryBound(to: UInt32.self).pointee = muted ? 1 : 0
          return noErr

        default:
          return kAudioHardwareUnspecifiedError
        }
      },
      setPropertyData: { deviceID, address, _, data in
        switch address.pointee.mSelector {
        case kAudioHardwareServiceDeviceProperty_VirtualMainVolume:
          let value = data.assumingMemoryBound(to: Float32.self).pointee
          volumes.withValue { $0[deviceID] = value }

        case kAudioDevicePropertyMute:
          let value = data.assumingMemoryBound(to: UInt32.self).pointee != 0
          mutes.withValue { $0[deviceID] = value }

        default:
          break
        }
        return noErr
      },
      propertyChanges: { targets in
        let isSystemDevices = targets.contains {
          $0.1.mSelector == kAudioHardwarePropertyDevices
        }
        if isSystemDevices {
          return deviceChanges
        }
        var seen = Set<AudioDeviceID>()
        let ids = targets.map(\.0).filter { seen.insert($0).inserted }
        return levelChanges(ids)
      },
    )
  }
}
