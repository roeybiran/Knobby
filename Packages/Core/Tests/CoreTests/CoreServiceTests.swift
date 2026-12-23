import AudioToolbox
import Clocks
import CoreGraphics
import Dependencies
import Foundation
import RBKit
import Synchronization
import Testing

@testable import Core

@Suite("CoreService")
struct CoreServiceTests {
  @Test("Coordinates audio and display subsystems into merged snapshots and routes commands")
  func coordinatesSubsystemsAndCommands() async {
    let clock = TestClock()
    let brightness = Mutex<Float>(0.5)
    let setVolumeCalls = Mutex<[(AudioDeviceID, Float)]>([])
    let setMutedCalls = Mutex<[(AudioDeviceID, Bool)]>([])
    let setBrightnessCalls = Mutex<[(CGDirectDisplayID, Float)]>([])
    let registeredCallback = LockIsolated<(@Sendable () -> Void)?>(nil)
    let notificationCenter = NotificationCenter()

    let service = withDependencies {
      $0.continuousClock = clock
      $0.notificationCenter = notificationCenter
      $0.audioObjectClient = AudioObjectClient(
        hasProperty: { _, address in
          address.pointee.mSelector == kAudioDevicePropertyMute
        },
        isPropertySettable: { _, address, outSettable in
          if address.pointee.mSelector == kAudioDevicePropertyMute {
            outSettable.pointee = DarwinBoolean(true)
            return noErr
          }
          return kAudioHardwareUnspecifiedError
        },
        getPropertyDataSize: { _, _, outSize in
          outSize.pointee = 0
          return noErr
        },
        getPropertyData: { _, _, _, _ in noErr },
        setPropertyData: { deviceID, address, _, data in
          switch address.pointee.mSelector {
          case kAudioHardwareServiceDeviceProperty_VirtualMainVolume:
            setVolumeCalls.withLock {
              $0.append((deviceID, data.assumingMemoryBound(to: Float32.self).pointee))
            }
          case kAudioDevicePropertyMute:
            setMutedCalls.withLock {
              $0.append((deviceID, data.assumingMemoryBound(to: UInt32.self).pointee != 0))
            }
          default:
            break
          }
          return noErr
        },
        propertyChanges: { _ in .never },
      )
      $0.screenClient.screens = {
        [
          Screen.mock(
            localizedName: "Display",
            deviceDescription: ScreenDeviceDescription(
              resolution: nil,
              colorSpaceName: nil,
              bitsPerSample: nil,
              isScreen: true,
              isPrinter: false,
              size: nil,
              cgDirectDisplayID: 10,
            ),
          ),
        ]
      }
      $0.displayServicesClient.getBrightness = { _, outBrightness in
        outBrightness.pointee = brightness.withLock { $0 }
        return 0
      }
      $0.displayServicesClient.setBrightness = { id, value in
        brightness.withLock { $0 = value }
        setBrightnessCalls.withLock { $0.append((id, value)) }
        return 0
      }
      $0.displayServicesClient.registerForBrightnessChangeNotifications = { displayID, observer, callback in
        if displayID == 10 {
          nonisolated(unsafe) let obs = observer
          registeredCallback.setValue {
            callback(obs, nil)
          }
        }
        return 0
      }
      $0.displayServicesClient.unregisterForBrightnessChangeNotifications = { _, _ in 0 }
    } operation: {
      CoreService()
    }

    let stream = await service.start()
    var iterator = stream.makeAsyncIterator()

    var latest = CoreSnapshot()
    while latest.controls.isEmpty {
      guard let next = await iterator.next() else { break }
      latest = next
    }
    #expect(latest.controls == [
      DeviceControl(kind: .display(10), deviceName: "Display", currentValue: 0.5),
    ])

    await service.performCommand(.setVolume(1, 0.7))
    await service.performCommand(.setMuted(1, true))
    await service.performCommand(.setBrightness(10, 0.9))

    #expect(setVolumeCalls.withLock { $0.map(\.1) } == [0.7])
    #expect(setMutedCalls.withLock { $0.map(\.1) } == [false, true])
    #expect(setBrightnessCalls.withLock { $0.map(\.1) } == [0.9])

    brightness.withLock { $0 = 0.3 }
    registeredCallback.value?()
    await clock.advance(by: .milliseconds(50))

    let refreshed = await iterator.next()
    #expect(refreshed?.controls == [
      DeviceControl(kind: .display(10), deviceName: "Display", currentValue: 0.3),
    ])

    await service.stop()
  }
}
