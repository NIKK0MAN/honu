import AVFoundation
import Flutter

/// Flutter's side of the players: each call names its player by the texture
/// it draws into.
public class HonuMpvPlugin: NSObject, FlutterPlugin {
  private let registry: FlutterTextureRegistry
  private let channel: FlutterMethodChannel
  private var players: [Int64: MpvPlayer] = [:]

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "honu/mpv", binaryMessenger: registrar.messenger())
    let plugin = HonuMpvPlugin(registrar.textures(), channel)
    registrar.addMethodCallDelegate(plugin, channel: channel)
  }

  init(_ registry: FlutterTextureRegistry, _ channel: FlutterMethodChannel) {
    self.registry = registry
    self.channel = channel
    super.init()
    // A call or an alarm, and headphones pulled out: the film waits.
    let center = NotificationCenter.default
    center.addObserver(
      self, selector: #selector(interrupted), name: AVAudioSession.interruptionNotification,
      object: nil)
    center.addObserver(
      self, selector: #selector(routeChanged), name: AVAudioSession.routeChangeNotification,
      object: nil)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    if call.method == "init" {
      players.values.forEach { $0.close() }
      players = [:]
      return result(nil)
    }
    if call.method == "open" {
      guard let url = args["url"] as? String,
        let player = MpvPlayer(
          url: url, headers: args["headers"] as? [String: String] ?? [:], registry: registry)
      else {
        return result(FlutterError(code: "open", message: "The player didn’t start.", details: nil))
      }
      let id = player.textureId
      players[id] = player
      player.onEvent = { [weak self] name, values in
        var all = values
        all["id"] = id
        self?.channel.invokeMethod(name, arguments: all)
      }
      return result(id)
    }
    guard let id = (args["id"] as? NSNumber)?.int64Value, let player = players[id] else {
      return result(nil)  // closed already
    }
    switch call.method {
    case "start": player.start()
    case "play": player.set("pause", "no")
    case "pause": player.set("pause", "yes")
    case "loop": player.set("loop-file", args["on"] as? Bool == true ? "inf" : "no")
    case "speed": player.set("speed", "\(args["speed"] as? Double ?? 1)")
    case "volume":
      // mpv's volume is cubed; Honu's is as it is.
      player.set("volume", "\(cbrt(args["volume"] as? Double ?? 1) * 100)")
    case "seek": player.seek(args["seconds"] as? Double ?? 0)
    case "position": return player.position { result($0) }
    case "audio": player.pick("aid", args["track"] as? Int)
    case "subtitle": player.pick("sid", args["track"] as? Int)
    case "subtitleFile": player.subtitleFile(args["url"] as? String ?? "")
    case "tracks": return player.describe { result($0) }
    case "close":
      players[id] = nil
      player.close()
    default: return result(FlutterMethodNotImplemented)
    }
    result(nil)
  }

  @objc private func interrupted(_ note: Notification) {
    let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
    if type == AVAudioSession.InterruptionType.began.rawValue { pauseAll() }
  }

  @objc private func routeChanged(_ note: Notification) {
    let why = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
    if why == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { pauseAll() }
  }

  private func pauseAll() {
    DispatchQueue.main.async { self.players.values.forEach { $0.pausedBySystem() } }
  }
}
