import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  var windowChannel: FlutterMethodChannel?
  var allowTerminate = false
  private var pendingFiles: [String] = []

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  /// Cmd+Q: let the app offer to save first.
  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if allowTerminate || windowChannel == nil { return .terminateNow }
    windowChannel?.invokeMethod("requestQuit", arguments: nil)
    return .terminateCancel
  }

  /// Files opened from Finder (double-click / drag onto the Dock icon).
  override func application(_ sender: NSApplication, openFiles filenames: [String]) {
    if let channel = windowChannel {
      for f in filenames { channel.invokeMethod("openFile", arguments: f) }
    } else {
      pendingFiles.append(contentsOf: filenames)
    }
    sender.reply(toOpenOrPrint: .success)
  }

  func takePendingFiles() -> [String] {
    let f = pendingFiles
    pendingFiles = []
    return f
  }
}
