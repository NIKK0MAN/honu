import Cocoa
import FlutterMacOS
import MediaPlayer

class MainFlutterWindow: NSWindow {
  private var desktop: FlutterMethodChannel?
  private var settingsReady = false

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    // The system's own frame (Figma D-note): traffic lights over a
    // see-through title bar, Honu's page running up underneath.
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    self.styleMask.insert(.fullSizeContentView)
    // Narrower than 1000, Honu shows the phone's pages (layout_mode.dart).
    self.minSize = NSSize(width: 375, height: 640)
    self.setContentSize(NSSize(width: 1440, height: 900))
    self.center()
    // Opens filling the screen; the size above is what a double-click on the
    // title bar brings back.
    self.zoom(nil)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // Honu's desktop bridge: fullscreen, and the Mac's Now Playing with the
    // media keys.
    let channel = FlutterMethodChannel(
      name: "honu/desktop",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    desktop = channel
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
    listenToMediaKeys()
    zoomOnTitleBarDoubleClick()
    // The Mac going to sleep (the lid closed): music pauses, as the Mac's
    // own apps do, and stays paused on waking.
    NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
    ) { [weak self] _ in
      self?.desktop?.invokeMethod("command", arguments: ["name": "pause"])
    }

    super.awakeFromNib()
  }

  /// Honu › Settings… in the menu bar; greyed out when Honu can't open it.
  @objc func openSettings(_ sender: Any?) {
    desktop?.invokeMethod("command", arguments: ["name": "settings"])
  }

  override func validateMenuItem(_ item: NSMenuItem) -> Bool {
    if item.action == #selector(openSettings(_:)) { return settingsReady }
    return super.validateMenuItem(item)
  }

  /// Honu draws under the see-through title bar, so a double-click there
  /// reaches Honu, not the Mac. Do what the Mac's setting says (System
  /// Settings › Desktop & Dock: fill the screen, minimise, or nothing).
  private func zoomOnTitleBarDoubleClick() {
    NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
      guard let self = self, event.window === self, event.clickCount == 2,
        !self.styleMask.contains(.fullScreen)
      else { return event }
      let titleBar = self.frame.height - self.contentLayoutRect.height
      let p = event.locationInWindow
      // In the title bar's strip, past the traffic lights.
      guard p.y >= self.frame.height - max(titleBar, 28), p.x > 80 else { return event }
      switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
      case "Minimize": self.miniaturize(nil)
      case "None": break
      default: self.zoom(nil)
      }
      return event
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: FlutterResult) {
    switch call.method {
    case "toggleFullScreen":
      toggleFullScreen(nil)
      result(nil)
    case "reduceMotion":
      result(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    case "settingsMenu":
      settingsReady = call.arguments as? Bool ?? false
      result(nil)
    case "nowPlaying":
      nowPlaying(call.arguments as? [String: Any])
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// The song the Mac shows (Control Centre, the lock screen), or none.
  private func nowPlaying(_ song: [String: Any]?) {
    let center = MPNowPlayingInfoCenter.default()
    guard let song = song else {
      center.nowPlayingInfo = nil
      center.playbackState = .stopped
      return
    }
    let playing = song["playing"] as? Bool ?? false
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: song["title"] as? String ?? "",
      MPMediaItemPropertyArtist: song["artist"] as? String ?? "",
      MPMediaItemPropertyAlbumTitle: song["album"] as? String ?? "",
      MPMediaItemPropertyPlaybackDuration: (song["duration"] as? Double ?? 0) / 1000,
      // The Mac counts on from here while the rate is 1.
      MPNowPlayingInfoPropertyElapsedPlaybackTime: (song["position"] as? Double ?? 0) / 1000,
      MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
      MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
    ]
    if let data = (song["art"] as? FlutterStandardTypedData)?.data,
      let image = NSImage(data: data)
    {
      info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
    center.nowPlayingInfo = info
    center.playbackState = playing ? .playing : .paused
  }

  /// Play/pause, next and previous keys, and the Now Playing controls,
  /// sent to Honu as commands.
  private func listenToMediaKeys() {
    let commands = MPRemoteCommandCenter.shared()
    func send(_ name: String, _ args: [String: Any] = [:]) -> MPRemoteCommandHandlerStatus {
      var all = args
      all["name"] = name
      desktop?.invokeMethod("command", arguments: all)
      return .success
    }
    commands.playCommand.addTarget { _ in send("play") }
    commands.pauseCommand.addTarget { _ in send("pause") }
    commands.togglePlayPauseCommand.addTarget { _ in send("toggle") }
    commands.nextTrackCommand.addTarget { _ in send("next") }
    commands.previousTrackCommand.addTarget { _ in send("previous") }
    commands.changePlaybackPositionCommand.addTarget { event in
      guard let e = event as? MPChangePlaybackPositionCommandEvent else {
        return .commandFailed
      }
      return send("seek", ["position": Int(e.positionTime * 1000)])
    }
  }
}
