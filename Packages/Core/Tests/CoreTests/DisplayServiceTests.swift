import Clocks
import CoreGraphics
import Dependencies
import Foundation
import RBKit
import Synchronization
import Testing

@testable import Core

@Suite("DisplayService")
struct DisplayServiceTests {
  @Test("Deduplicates display IDs, debounces echo notifications during rapid writes, and reacts to external brightness changes")
  func deduplicationAndDebounce() async {
    let clock = TestClock()
    let brightness = Mutex<Float>(0.5)
    let brightnessReads = Mutex(0)
    let registeredCallback = LockIsolated<(@Sendable () -> Void)?>(nil)
    let notificationCenter = NotificationCenter()

    let service = withDependencies {
      $0.continuousClock = clock
      $0.notificationCenter = notificationCenter
      $0.screenClient.screens = {
        [
          Screen.mock(
            localizedName: "Studio Display",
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
          Screen.mock(
            localizedName: "Studio Display Mirror",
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
        brightnessReads.withLock { $0 += 1 }
        outBrightness.pointee = brightness.withLock { $0 }
        return 0
      }
      $0.displayServicesClient.setBrightness = { _, value in
        brightness.withLock { $0 = value }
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
      DisplayService()
    }

    let stream = await service.start()
    var iterator = stream.makeAsyncIterator()

    let initial = await iterator.next()
    #expect(initial == [
      DeviceControl(kind: .display(10), deviceName: "Studio Display", currentValue: 0.5),
    ])
    #expect(brightnessReads.withLock { $0 } == 1)

    await service.setBrightness(0.6, for: 10)
    registeredCallback.value?()
    await clock.advance(by: .milliseconds(20))

    await service.setBrightness(0.8, for: 10)
    registeredCallback.value?()
    await clock.advance(by: .milliseconds(50))

    #expect(brightness.withLock { $0 } == 0.8)

    brightness.withLock { $0 = 0.25 }
    registeredCallback.value?()
    await clock.advance(by: .milliseconds(50))

    let externalUpdate = await iterator.next()
    #expect(externalUpdate == [
      DeviceControl(kind: .display(10), deviceName: "Studio Display", currentValue: 0.25),
    ])

    await service.stop()
  }
}
