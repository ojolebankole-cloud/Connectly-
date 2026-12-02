import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // A music player should keep its audio service alive when its last window
  // is closed. The user can still quit explicitly from the app menu.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationShouldHandleReopen(
    _ sender: NSApplication,
    hasVisibleWindows flag: Bool
  ) -> Bool {
    if !flag {
      sender.windows.first?.makeKeyAndOrderFront(nil)
    }
    return true
  }
}
