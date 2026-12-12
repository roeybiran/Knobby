import AudioToolbox
import Foundation

nonisolated struct AudioToolboxClient: Sendable {
  struct Device: Identifiable, Hashable, Sendable {
    let id: AudioDeviceID
    let name: String
  }

  var outputDevices: @Sendable () -> [Device]
  var getVolume: @Sendable (_ deviceID: AudioDeviceID) -> Float
  var setVolume: @Sendable (_ deviceID: AudioDeviceID, _ volume: Float) -> Void
  var isMuted: @Sendable (_ deviceID: AudioDeviceID) -> Bool
  var setMuted: @Sendable (_ deviceID: AudioDeviceID, _ muted: Bool) -> Void
  var observeOutputDevices: @MainActor @Sendable (@escaping @Sendable () -> Void) -> @MainActor () -> Void
}
