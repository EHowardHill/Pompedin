import Cocoa
import FlutterMacOS
import macos_window_utils

/// Main window. Hosts Flutter inside a vibrancy view (native translucent
/// sidebars via macos_window_utils) and remembers its frame between launches.
/// Close interception is handled on the Dart side through the plugin's
/// window delegate; this channel covers quit, title and Finder file opens.
class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let windowFrame = self.frame
    let macOSWindowUtilsViewController = MacOSWindowUtilsViewController()
    self.contentViewController = macOSWindowUtilsViewController
    self.setFrame(windowFrame, display: true)
    self.minSize = NSSize(width: 960, height: 620)
    if !self.setFrameUsingName("PompedinMainWindow") {
      self.setContentSize(NSSize(width: 1440, height: 900))
      self.center()
    }
    self.setFrameAutosaveName("PompedinMainWindow")

    MainFlutterWindowManipulator.start(mainFlutterWindow: self)

    let flutterViewController = macOSWindowUtilsViewController.flutterViewController
    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(
      name: "pompedin/window", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "quit":
        (NSApp.delegate as? AppDelegate)?.allowTerminate = true
        NSApp.terminate(nil)
        result(nil)
      case "setDocument":
        // args: [path or null, dirty]
        if let args = call.arguments as? [Any] {
          if let path = args.first as? String {
            self.representedURL = URL(fileURLWithPath: path)
            self.title = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
          } else {
            self.representedURL = nil
            self.title = "Untitled"
          }
          self.isDocumentEdited = (args.count > 1 ? args[1] as? Bool : false) ?? false
        }
        result(nil)
      case "pendingOpenFiles":
        result((NSApp.delegate as? AppDelegate)?.takePendingFiles() ?? [])
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    (NSApp.delegate as? AppDelegate)?.windowChannel = channel

    super.awakeFromNib()
  }
}
