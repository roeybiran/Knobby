import AudioToolbox
import Dependencies
import DependenciesMacros
import Foundation

// MARK: - AudioObjectClient

@DependencyClient
struct AudioObjectClient: Sendable {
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

  var propertyChanges: @Sendable (
    _ targets: [(AudioObjectID, AudioObjectPropertyAddress)],
  ) -> AsyncStream<Void> = { _ in .never }
}

// MARK: DependencyKey

extension AudioObjectClient: DependencyKey {
  static let liveValue = Self(
    hasProperty: { AudioObjectHasProperty($0, $1) },
    isPropertySettable: { AudioObjectIsPropertySettable($0, $1, $2) },
    getPropertyDataSize: { AudioObjectGetPropertyDataSize($0, $1, 0, nil, $2) },
    getPropertyData: { AudioObjectGetPropertyData($0, $1, 0, nil, $2, $3) },
    setPropertyData: { AudioObjectSetPropertyData($0, $1, 0, nil, $2, $3) },
    propertyChanges: { targets in
      guard !targets.isEmpty else { return .never }
      return AsyncStream { continuation in
        let queue = DispatchQueue(label: .AUDIO_LISTENER_QUEUE_LABEL)
        let listener: AudioObjectPropertyListenerBlock = { _, _ in
          continuation.yield()
        }

        for (objectID, address) in targets {
          var addr = address
          AudioObjectAddPropertyListenerBlock(objectID, &addr, queue, listener)
        }

        nonisolated(unsafe) let listenerBox = listener
        continuation.onTermination = { _ in
          for (objectID, address) in targets {
            var addr = address
            AudioObjectRemovePropertyListenerBlock(objectID, &addr, queue, listenerBox)
          }
        }
      }
    },
  )

  static let testValue = Self()
}

extension DependencyValues {
  var audioObjectClient: AudioObjectClient {
    get { self[AudioObjectClient.self] }
    set { self[AudioObjectClient.self] = newValue }
  }
}
