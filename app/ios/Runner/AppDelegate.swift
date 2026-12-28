import ActivityKit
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
    fetches.attach(messenger: registrar.messenger())
  }

  private var songs: Songs?

  /// Downloads go on with the phone locked or Honu in the background: iOS
  /// wakes Honu when they finish, and this tells it it's done.
  override func application(
    _ application: UIApplication,
    handleEventsForBackgroundURLSession identifier: String,
    completionHandler: @escaping () -> Void
  ) {
    fetches.finished[identifier] = completionHandler
    fetches.reconnect()  // woken in the background: Flutter may not be up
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

/// Songs on the iPhone, through Apple's own player (lib/core/playback/
/// native_song.dart): mdk's sound reached iOS late with the phone locked
/// and glitched; AVPlayer is made for playing on in the background. One
/// player per song, so the next can open while this one plays.
class Songs {
  private let channel: FlutterMethodChannel
  private var players: [Int: AVPlayer] = [:]
  private var watching: [Int: [NSObjectProtocol]] = [:]
  private var status: [Int: NSKeyValueObservation] = [:]
  /// Songs still opening: how to answer Honu, which waits for it.
  private var opening: [Int: FlutterResult] = [:]
  /// Songs Honu wants playing, and those a call stopped.
  private var playing: Set<Int> = [], stopped: Set<Int> = []

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "honu/song", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
    // iOS pauses songs by itself: for a call (then says whether to carry
    // on after), or when the headphones go. Honu shows what happened.
    let center = NotificationCenter.default
    center.addObserver(
      forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
    ) { [weak self] note in self?.interrupted(note.userInfo ?? [:]) }
    center.addObserver(
      forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
    ) { [weak self] note in
      let why = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
      if why == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
        _ = self?.pauseAll()
      }
    }
  }

  private func interrupted(_ info: [AnyHashable: Any]) {
    let type = info[AVAudioSessionInterruptionTypeKey] as? UInt
    if type == AVAudioSession.InterruptionType.began.rawValue {
      stopped = pauseAll()
      return
    }
    let options = AVAudioSession.InterruptionOptions(
      rawValue: info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
    let back = stopped
    stopped = []
    guard options.contains(.shouldResume), !back.isEmpty else { return }
    try? AVAudioSession.sharedInstance().setActive(true)
    back.forEach { channel.invokeMethod("resume", arguments: $0) }
  }

  /// Pauses what plays and tells Honu; answers which songs they were.
  private func pauseAll() -> Set<Int> {
    let were = playing
    playing = []
    for id in were {
      players[id]?.pause()
      channel.invokeMethod("paused", arguments: id)
    }
    return were
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let id = args["id"] as? Int ?? -1
    let player = players[id]
    switch call.method {
    case "open":
      open(id, args, result)
    case "play":
      if player != nil { playing.insert(id) }
      player?.play()
      result(nil)
    case "pause":
      playing.remove(id)
      stopped.remove(id)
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
      return result(FlutterError(code: "url", message: "Can't play this address", details: nil))
    }
    let headers = args["headers"] as? [String: String] ?? [:]
    let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
    let item = AVPlayerItem(asset: asset)
    let player = AVPlayer(playerItem: item)
    players[id] = player
    opening[id] = result
    status[id] = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
      DispatchQueue.main.async {
        guard item.status != .unknown, let result = self?.opening.removeValue(forKey: id)
        else { return }
        if item.status == .failed {
          result(FlutterError(
            code: "open", message: item.error?.localizedDescription ?? "Can't open", details: nil))
          return
        }
        let d = item.duration.seconds
        result(d.isFinite ? Int(d * 1000) : 0)
      }
    }
    // Over: Honu moves on. Broken off mid-song: it opens it again.
    let center = NotificationCenter.default
    watching[id] = [
      (AVPlayerItem.didPlayToEndTimeNotification, "ended"),
      (AVPlayerItem.failedToPlayToEndTimeNotification, "cut"),
    ].map { name, said in
      center.addObserver(forName: name, object: item, queue: .main) { [weak self] _ in
        self?.playing.remove(id)
        self?.channel.invokeMethod(said, arguments: id)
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
    playing.remove(id)
    stopped.remove(id)
    players.removeValue(forKey: id)?.pause()
    status.removeValue(forKey: id)?.invalidate()
    watching.removeValue(forKey: id)?.forEach(NotificationCenter.default.removeObserver)
    opening.removeValue(forKey: id)?(
      FlutterError(code: "closed", message: "Closed before it opened", details: nil))
  }
}

/// Downloads to this phone in iOS's background sessions (lib/core/
/// downloads.dart asks over "honu/download"), so they carry on with the
/// phone locked, Honu in the background or closed by iOS. Each one moves
/// straight to the path Honu gave, so a download that finished while Honu
/// wasn't running is found there next time. Two sessions: one may use
/// cellular data, one waits for Wi-Fi.
let fetches = Fetches()

class Fetches: NSObject, URLSessionDownloadDelegate {
  private var channel: FlutterMethodChannel?
  /// iOS's "all done" for a session, called once Honu has handled them.
  var finished: [String: () -> Void] = [:]
  /// The app's folder: an update of Honu can move it, so paths are kept from
  /// here on.
  private static let home = NSHomeDirectory()
  private static let most: Int64 = 128 << 30
  private func path(_ id: String) -> String? {
    guard let kept = paths[id] else { return nil }
    return kept.hasPrefix("~") ? Fetches.home + kept.dropFirst() : kept
  }

  /// Where each download (by item id) goes when it arrives.
  private var paths: [String: String] {
    get { UserDefaults.standard.dictionary(forKey: "honu.fetchPaths") as? [String: String] ?? [:] }
    set { UserDefaults.standard.set(newValue, forKey: "honu.fetchPaths") }
  }
  private var told: [String: Date] = [:]

  private lazy var anyNetwork = session("dev.honu.downloads", cellular: true)
  private lazy var wifiOnly = session("dev.honu.downloads.wifi", cellular: false)

  private func session(_ id: String, cellular: Bool) -> URLSession {
    let config = URLSessionConfiguration.background(withIdentifier: id)
    config.allowsCellularAccess = cellular
    config.sessionSendsLaunchEvents = true
    config.isDiscretionary = false
    return URLSession(configuration: config, delegate: self, delegateQueue: .main)
  }

  func attach(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "honu/download", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
    keepFromBackup()
    reconnect()
  }

  /// Downloads can be fetched again: they don't fill the iCloud backup.
  /// The folder is lib/core/downloads.dart's.
  private func keepFromBackup() {
    let files = FileManager.default
    guard
      var folder = files.urls(for: .libraryDirectory, in: .userDomainMask).first?
        .appendingPathComponent("Downloads", isDirectory: true)
    else { return }
    try? files.createDirectory(at: folder, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? folder.setResourceValues(values)
  }

  /// Reconnects to downloads still running from before (Honu was closed
  /// meanwhile, e.g. by iOS while offline): the island follows them again,
  /// and one left showing with nothing coming ends.
  func reconnect() {
    tasks { all in
      for t in all where t.state == .running || t.state == .suspended {
        guard let id = t.taskDescription else { continue }
        self.coming[id] = (t.countOfBytesReceived, max(0, t.countOfBytesExpectedToReceive))
      }
      self.island(final: true)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let id = args["id"] as? String ?? ""
    switch call.method {
    case "start":
      guard let url = URL(string: args["url"] as? String ?? ""),
        let to = args["to"] as? String
      else { return result(nil) }
      let cellular = args["cellular"] as? Bool ?? true
      paths[id] = to.hasPrefix(Fetches.home) ? "~" + to.dropFirst(Fetches.home.count) : to
      names[id] = args["name"] as? String ?? "Download"
      let size = (args["size"] as? NSNumber)?.int64Value ?? 0
      tasks { all in
        // Already on its way (from before Honu restarted): leave it.
        if all.contains(where: { $0.taskDescription == id }) { return result(nil) }
        if let room = self.room, size > room {
          self.paths[id] = nil
          return result("noRoom")
        }
        var request = URLRequest(url: url)
        for (k, v) in args["headers"] as? [String: String] ?? [:] {
          request.setValue(v, forHTTPHeaderField: k)
        }
        let task = (cellular ? self.anyNetwork : self.wifiOnly).downloadTask(with: request)
        task.taskDescription = id
        task.resume()
        self.coming[id] = (0, size)
        self.island()
        result(nil)
      }
    case "cancel":
      paths[id] = nil
      coming[id] = nil
      island()
      tasks { all in
        all.filter { $0.taskDescription == id }.forEach { $0.cancel() }
        result(nil)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Bytes a new download may take: what's free, less what's still coming and
  /// a gigabyte the phone needs for itself.
  private var room: Int64? {
    let home = URL(fileURLWithPath: Fetches.home)
    guard
      let free = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        .volumeAvailableCapacityForImportantUsage
    else { return nil }
    return free - (1 << 30) - coming.values.reduce(0) { $0 + max(0, $1.total - $1.bytes) }
  }

  private func tasks(_ then: @escaping ([URLSessionTask]) -> Void) {
    anyNetwork.getAllTasks { a in
      self.wifiOnly.getAllTasks { b in DispatchQueue.main.async { then(a + b) } }
    }
  }

  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask,
    didWriteData _: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
  ) {
    guard let id = downloadTask.taskDescription else { return }
    // More than any film (lib/core/files.dart, mostToSave): a server can send without end.
    if totalBytesWritten > Fetches.most { return downloadTask.cancel() }
    // A few a second is enough for the rings.
    if let last = told[id], Date().timeIntervalSince(last) < 0.25 { return }
    told[id] = Date()
    coming[id] = (totalBytesWritten, max(0, totalBytesExpectedToWrite))
    island()
    channel?.invokeMethod(
      "progress",
      arguments: ["id": id, "bytes": totalBytesWritten, "total": totalBytesExpectedToWrite])
  }

  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
  ) {
    guard let id = downloadTask.taskDescription, let to = path(id) else { return }
    let size = (try? location.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
    if !isFile(downloadTask) || size == 0 { return }  // reported as failed below
    let dest = URL(fileURLWithPath: to)
    try? FileManager.default.createDirectory(
      at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? FileManager.default.removeItem(at: dest)
    // It must move now: iOS deletes the temporary file after this returns.
    try? FileManager.default.moveItem(at: location, to: dest)
  }

  /// The server sent the file: not an error, or a hotel's sign-in page
  /// (which says 200 too). 206: iOS carried on a cut-off one.
  private func isFile(_ task: URLSessionTask) -> Bool {
    guard let r = task.response as? HTTPURLResponse else { return true }
    return (r.statusCode == 200 || r.statusCode == 206) && r.mimeType != "text/html"
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    guard let id = task.taskDescription else { return }
    told[id] = nil
    let status = (task.response as? HTTPURLResponse)?.statusCode ?? 200
    let path = path(id)
    paths[id] = nil
    let ok = error == nil && isFile(task) && path.map { FileManager.default.fileExists(atPath: $0) } == true
    // Only a saved one counts as here; a failed one starts again later.
    if coming.removeValue(forKey: id) != nil, ok { arrived += 1 }
    island(final: coming.isEmpty)
    if ok {
      channel?.invokeMethod("done", arguments: ["id": id])
    } else {
      let why = error?.localizedDescription ?? "server said \(status)"
      channel?.invokeMethod("failed", arguments: [
        "id": id, "error": why, "status": status, "tooMuch": task.countOfBytesReceived > Fetches.most,
      ])
    }
  }

  // The Dynamic Island and lock screen (ios/DownloadsActivity): what's
  // coming, all of it together.
  private var names: [String: String] = [:]
  private var coming: [String: (bytes: Int64, total: Int64)] = [:]
  private var arrived = 0
  private var activity: Any?  // Activity<DownloadsAttributes>, iOS 16.2+
  private var shown = Date.distantPast

  private func island(final: Bool = false) {
    guard #available(iOS 16.2, *) else { return }
    // One left from before Honu was last closed: carry it on (or end it),
    // not a second beside it that leaves this one stuck.
    let showing = Activity<DownloadsAttributes>.activities.filter {
      $0.activityState == .active || $0.activityState == .stale
    }
    if activity == nil, let old = showing.first { activity = old }
    for extra in showing.dropFirst() {
      Task { await extra.end(nil, dismissalPolicy: .immediate) }
    }
    // Once a second is plenty (and what iOS allows to show smoothly).
    if !final && Date().timeIntervalSince(shown) < 1 && activity != nil { return }
    shown = Date()
    let total = coming.values.reduce(Int64(0)) { $0 + $1.total }
    let bytes = coming.values.reduce(Int64(0)) { $0 + $1.bytes }
    let left = coming.count
    let all = left + arrived
    let state = DownloadsAttributes.ContentState(
      title: left == 1
        ? (names[coming.keys.first!] ?? "Download")
        : left == 0
          ? "\(arrived) \(arrived == 1 ? "download" : "downloads")"
          : "\(arrived) of \(all)",
      progress: left == 0
        ? 1 : (Double(arrived) + (total > 0 ? Double(bytes) / Double(total) : 0) * Double(left))
          / Double(max(1, all)),
      left: left)
    let content = ActivityContent(state: state, staleDate: nil)
    if let current = activity as? Activity<DownloadsAttributes> {
      let none = arrived == 0  // read now: it's reset below
      Task {
        if left == 0 {
          // Nothing arrived this time (one left from before): just go.
          await current.end(
            content,
            dismissalPolicy: none ? .immediate : .after(Date().addingTimeInterval(4)))
        } else {
          await current.update(content)
        }
      }
      if left == 0 {
        activity = nil
        arrived = 0
      }
    } else if left > 0, ActivityAuthorizationInfo().areActivitiesEnabled {
      activity = try? Activity.request(
        attributes: DownloadsAttributes(), content: content, pushType: nil)
    }
  }

  func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    guard let id = session.configuration.identifier else { return }
    DispatchQueue.main.async { self.finished.removeValue(forKey: id)?() }
  }
}

/// The same as ios/DownloadsActivity's (iOS matches them by name).
@available(iOS 16.1, *)
struct DownloadsAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var title: String
    var progress: Double
    var left: Int
  }
}
