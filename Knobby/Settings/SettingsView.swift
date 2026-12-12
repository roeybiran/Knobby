import ComposableArchitecture
import KeyboardShortcuts
import SwiftUI

struct SettingsView: View {
  let store: StoreOf<Settings>
  let statusItem: NSStatusItem
  let window: NSWindow?

  init(store: StoreOf<Settings>, statusItem: NSStatusItem, window: NSWindow? = nil) {
    self.store = store
    self.statusItem = statusItem
    self.window = window
  }

  var body: some View {
    Form {
      Toggle(
        "Launch at Login",
        isOn: Binding(
          get: { store.launchesAtLogin },
          set: { store.send(.launchAtLoginToggled($0)) },
        ),
      )
      Toggle(
        "Show Menu Bar Extra",
        isOn: Binding(
          get: { store.showsMenuBarExtra },
          set: { isOn in
            statusItem.isVisible = isOn
            store.send(.menuBarExtraToggled(statusItem.isVisible))
          },
        ),
      )
      KeyboardShortcuts.Recorder("Keyboard Shortcut", name: .toggleKnobby)
    }
    .formStyle(.grouped)
    .frame(width: 340)
    // Both settings can change behind our back: the login item in System Settings,
    // the menu bar extra by dragging it out of the menu bar.
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification, object: window)) { _ in
      store.send(.syncedWithSystem(showsMenuBarExtra: statusItem.isVisible))
    }
    .alert(
      "Couldn’t Change Launch at Login",
      isPresented: Binding(
        get: { store.launchAtLoginError != nil },
        set: { if !$0 { store.send(.alertDismissed) } },
      ),
    ) {
      Button("OK") {}
    } message: {
      Text(store.launchAtLoginError ?? "")
    }
  }
}

#Preview {
  SettingsView(
    store: Store(initialState: Settings.State(launchesAtLogin: false, showsMenuBarExtra: true)) {
      Settings()
    },
    statusItem: NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength),
  )
}
