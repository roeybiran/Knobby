import Clocks
import CoreGraphics
import Dependencies
import Foundation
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
    let (brightnessChanges, brightnessContinuation) = AsyncStream<Void>.makeStream()

    let service = withDependencies {
      $0.continuousClock = clock
      $0.displayScreenClient.screens = {
        [
          ScreenClient.Screen(id: 10, name: "Studio Display"),
          ScreenClient.Screen(id: 10, name: "Studio Display Mirror"),
        ]
      }
      $0.displayScreenClient.screenParameterChanges = { .never }
      $0.displayServicesClient.getBrightness = { _ in
        brightnessReads.withLock { $0 += 1 }
        return brightness.withLock { $0 }
      }
      $0.displayServicesClient.setBrightness = { _, value in
        brightness.withLock { $0 = value }
      }
      $0.displayServicesClient.brightnessChanges = { ids in
        ids == [10] ? brightnessChanges : .never
      }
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

    await service.setActiveMonitoring(true)

    await service.setBrightness(0.6, for: 10)
    brightnessContinuation.yield()
    await clock.advance(by: .milliseconds(20))

    await service.setBrightness(0.8, for: 10)
    brightnessContinuation.yield()
    await clock.advance(by: .milliseconds(50))

    #expect(brightness.withLock { $0 } == 0.8)

    brightness.withLock { $0 = 0.25 }
    brightnessContinuation.yield()
    await clock.advance(by: .milliseconds(50))

    let externalUpdate = await iterator.next()
    #expect(externalUpdate == [
      DeviceControl(kind: .display(10), deviceName: "Studio Display", currentValue: 0.25),
    ])

    await service.setActiveMonitoring(false)
    await service.stop()
  }
}
