import Foundation

extension Duration {
  static let LEVEL_CHANGE_DEBOUNCE = Self.milliseconds(50)
}

extension String {
  static let AUDIO_DEVICE_LISTENER_QUEUE_LABEL = "com.roeybiran.knobby.audio-listener"
  static let AUDIO_LEVEL_LISTENER_QUEUE_LABEL = "com.roeybiran.knobby.audio-level-listener"
  static let DISPLAY_SERVICES_FRAMEWORK_PATH = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
}
