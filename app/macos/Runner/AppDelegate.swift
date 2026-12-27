import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  // The Help menu: the same pages as in Settings › About.
  @objc func openHelp(_ sender: Any?) { openPage("help") }
  @objc func openPrivacy(_ sender: Any?) { openPage("privacy") }

  private func openPage(_ name: String) {
    NSWorkspace.shared.open(
      URL(string: "https://github.com/NIKK0MAN/honu/blob/main/docs/\(name).md")!)
  }
}
