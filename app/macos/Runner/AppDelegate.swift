import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationWillFinishLaunching(_ notification: Notification) {
    if let bundleID = Bundle.main.bundleIdentifier {
      let current = NSRunningApplication.current
      for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
      where app.processIdentifier != current.processIdentifier {
        if let otherLaunch = app.launchDate, let currentLaunch = current.launchDate,
           otherLaunch != currentLaunch {
          if otherLaunch < currentLaunch { _ = app.terminate() }
        } else if app.processIdentifier < current.processIdentifier {
          _ = app.terminate()
        }
      }
    }
    super.applicationWillFinishLaunching(notification)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
