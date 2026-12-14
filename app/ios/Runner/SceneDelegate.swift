import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    // macos_ui clears its sidebars to show the window behind them (vibrancy
    // on macOS). Match the sidebar colours in app_shell.dart: the grouped
    // background in light mode, the elevated dark grey in dark mode
    // (.systemGroupedBackground is pure black there).
    window?.backgroundColor = UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255, alpha: 1)
        : UIColor(red: 0xF2 / 255, green: 0xF2 / 255, blue: 0xF7 / 255, alpha: 1)
    }
    if let flutter = window?.rootViewController as? FlutterViewController {
      flutter.isViewOpaque = false
      flutter.view.backgroundColor = .clear
    }
  }
}
