import Cocoa

let app = NSApplication.shared

if NSClassFromString("XCTestCase") == nil {
  let appDelegate = AppDelegate()
  app.delegate = appDelegate
  withExtendedLifetime(appDelegate) {
    app.run()
  }
} else {
  app.run()
}
