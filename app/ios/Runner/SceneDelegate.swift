import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    // macos_ui clears its sidebars to show the window behind them (vibrancy
    // on macOS); here that's the iPadOS grouped background.
    window?.backgroundColor = .systemGroupedBackground
    if let flutter = window?.rootViewController as? FlutterViewController {
      flutter.isViewOpaque = false
      flutter.view.backgroundColor = .clear
    }
  }
}
