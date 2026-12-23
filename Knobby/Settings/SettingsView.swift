import HotKeyRecorder
import RBKit
import SwiftUI

struct SettingsView: View {
  var body: some View {
    Section {
      HotKeyRecorderView(
        configuration: HotKeyConfiguration(id: .toggleKnobby, title: "Keyboard Shortcut")
      )
    }
  }
}

#Preview {
  Form {
    SettingsView()
  }
  .formStyle(.grouped)
  .frame(width: 400)
}
