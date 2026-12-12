import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {

}

/// Flutter's view, without iOS 26's soft blur under the status bar: Flutter
/// keeps a hidden scroll view (tap the status bar to scroll to the top), and
/// iOS 26 gives every scroll view that edge blur, which smudged art drawn
/// behind the clock and camera.
class HonuViewController: FlutterViewController {
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    if #available(iOS 26.0, *) {
      for case let scroll as UIScrollView in view.subviews {
        scroll.topEdgeEffect.isHidden = true
      }
    }
  }
}
