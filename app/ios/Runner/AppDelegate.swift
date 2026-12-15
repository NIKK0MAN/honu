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

    songs = Songs(messenger: registrar.messenger())
  }

  private var songs: Songs?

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

/// Songs on the iPhone, through Apple's own player (lib/core/playback/
/// native_song.dart): mdk's sound reached iOS late with the phone locked
/// and glitched; AVPlayer is made for playing on in the background. One
/// player per song, so the next can open while this one plays.
class Songs {
  private let channel: FlutterMethodChannel
  private var players: [Int: AVPlayer] = [:]
  private var watching: [Int: [NSObjectProtocol]] = [:]
  private var status: [Int: NSKeyValueObservation] = [:]

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "honu/song", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let id = args["id"] as? Int ?? -1
    let player = players[id]
    switch call.method {
    case "open":
      open(id, args, result)
    case "play":
      player?.play()
      result(nil)
    case "pause":
      player?.pause()
      result(nil)
    case "seek":
      let at = CMTime(value: CMTimeValue(args["ms"] as? Int ?? 0), timescale: 1000)
      guard let player = player else { return result(nil) }
      player.seek(to: at, toleranceBefore: .zero, toleranceAfter: .zero) { _ in result(nil) }
    case "volume":
      player?.volume = Float(args["volume"] as? Double ?? 1)
      result(nil)
    case "position":
      let t = player?.currentTime().seconds ?? 0
      result(t.isFinite ? Int(t * 1000) : 0)
    case "close":
      close(id)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Opens a song; answers its length in ms once it can play, or an error.
  private func open(_ id: Int, _ args: [String: Any], _ result: @escaping FlutterResult) {
    guard let link = args["url"] as? String, let given = URL(string: link),
      let url = Songs.playable(given)
    else {
      return result(FlutterError(code: "url", message: "Can't play \(link)", details: nil))
    }
    let headers = args["headers"] as? [String: String] ?? [:]
    let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
    let item = AVPlayerItem(asset: asset)
    let player = AVPlayer(playerItem: item)
    players[id] = player
    var answered = false
    status[id] = item.observe(\.status, options: [.initial, .new]) { item, _ in
      DispatchQueue.main.async {
        guard !answered, item.status != .unknown else { return }
        answered = true
        if item.status == .failed {
          result(FlutterError(
            code: "open", message: item.error?.localizedDescription ?? "Can't open", details: nil))
          return
        }
        let d = item.duration.seconds
        result(d.isFinite ? Int(d * 1000) : 0)
      }
    }
    // Over (or broken off mid-song): Honu moves on.
    let center = NotificationCenter.default
    watching[id] = [
      AVPlayerItem.didPlayToEndTimeNotification,
      AVPlayerItem.failedToPlayToEndTimeNotification,
    ].map { name in
      center.addObserver(forName: name, object: item, queue: .main) { [weak self] _ in
        self?.channel.invokeMethod("ended", arguments: id)
      }
    }
  }

  /// Downloads are saved without an extension, which Apple's player needs:
  /// a link named by the file's kind, read from its first bytes. Nil for a
  /// kind it doesn't play.
  static func playable(_ url: URL) -> URL? {
    guard url.isFileURL, url.pathExtension.isEmpty else { return url }
    guard let file = FileHandle(forReadingAtPath: url.path) else { return nil }
    let head = [UInt8](file.readData(ofLength: 12))
    file.closeFile()
    func starts(_ s: String, at i: Int = 0) -> Bool {
      head.count >= i + s.utf8.count && Array(head[i..<i + s.utf8.count]) == Array(s.utf8)
    }
    let kind: String
    if starts("fLaC") { kind = "flac" }
    else if starts("ftyp", at: 4) { kind = "m4a" }
    else if starts("RIFF") { kind = "wav" }
    else if starts("FORM") { kind = "aiff" }
    else if starts("caff") { kind = "caf" }
    else if starts("ID3") || (head.count > 1 && head[0] == 0xFF && head[1] & 0xE0 == 0xE0) {
      kind = head.count > 1 && head[1] & 0x06 == 0 ? "aac" : "mp3"  // ADTS has layer 0
    } else { return nil }
    let named = FileManager.default.temporaryDirectory
      .appendingPathComponent(url.lastPathComponent).appendingPathExtension(kind)
    if !FileManager.default.fileExists(atPath: named.path) {
      try? FileManager.default.linkItem(at: url, to: named)
    }
    return FileManager.default.fileExists(atPath: named.path) ? named : nil
  }

  private func close(_ id: Int) {
    players.removeValue(forKey: id)?.pause()
    status.removeValue(forKey: id)?.invalidate()
    watching.removeValue(forKey: id)?.forEach(NotificationCenter.default.removeObserver)
  }
}
