import AVFoundation
import Flutter
import MediaPlayer
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var nowPlayingChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Music plays on with the phone locked or in another app (with the
    // background audio mode in Info.plist), and past the silent switch.
    // Only set here: the session goes active when something plays, so
    // opening Honu doesn't stop another app's music.
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // The Now Playing half of Honu's desktop bridge (lib/core/desktop_bridge
    // .dart; the Mac's is in macos/Runner/MainFlutterWindow.swift): the song
    // on the lock screen and in Control Centre, and their controls, AirPods
    // and car buttons sent back to Honu.
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HonuNowPlaying")
    else { return }
    let channel = FlutterMethodChannel(
      name: "honu/desktop", binaryMessenger: registrar.messenger())
    nowPlayingChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "nowPlaying":
        self?.nowPlaying(call.arguments as? [String: Any])
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    listenToRemoteCommands()
  }

  /// The song the lock screen and Control Centre show, or none.
  private func nowPlaying(_ song: [String: Any]?) {
    let center = MPNowPlayingInfoCenter.default()
    guard let song = song else {
      center.nowPlayingInfo = nil
      return
    }
    let playing = song["playing"] as? Bool ?? false
    if playing {
      try? AVAudioSession.sharedInstance().setActive(true)
    }
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: song["title"] as? String ?? "",
      MPMediaItemPropertyArtist: song["artist"] as? String ?? "",
      MPMediaItemPropertyAlbumTitle: song["album"] as? String ?? "",
      MPMediaItemPropertyPlaybackDuration: (song["duration"] as? Double ?? 0) / 1000,
      // iOS counts on from here while the rate is 1.
      MPNowPlayingInfoPropertyElapsedPlaybackTime: (song["position"] as? Double ?? 0) / 1000,
      MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
      MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
    ]
    if let data = (song["art"] as? FlutterStandardTypedData)?.data,
      let image = UIImage(data: data)
    {
      info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
    center.nowPlayingInfo = info
  }

  /// The lock screen's and Control Centre's controls, headphone and car
  /// buttons, sent to Honu as commands.
  private func listenToRemoteCommands() {
    let commands = MPRemoteCommandCenter.shared()
    func send(_ name: String, _ args: [String: Any] = [:]) -> MPRemoteCommandHandlerStatus {
      var all = args
      all["name"] = name
      nowPlayingChannel?.invokeMethod("command", arguments: all)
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
