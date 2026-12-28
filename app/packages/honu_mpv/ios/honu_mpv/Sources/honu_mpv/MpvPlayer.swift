import AVFoundation
import Flutter
import Mpv
import UIKit

/// One film in mpv. mpv's core is only talked to from [work], and only
/// [picture] draws: mpv can lock up if its drawing thread calls its core.
final class MpvPlayer {
  private(set) var textureId: Int64 = 0
  /// Called on the main thread.
  var onEvent: ((String, [String: Any]) -> Void)?

  private let mpv: OpaquePointer
  private let work = DispatchQueue(label: "honu.mpv", qos: .userInitiated)
  private let picture: MpvPicture
  private let registry: FlutterTextureRegistry
  private let url: String
  private let headers: [String: String]
  private var closed = false  // main thread
  private var away = false  // main thread
  private var observers: [NSObjectProtocol] = []

  // On [work]:
  private var loaded = false
  private var ready = false
  private var size = CGSize.zero
  private var target: Double?  // where a jump goes, until it's there
  private var jumps = 0
  private var file: Int64?  // the subtitle file added last
  private var wantedFile: String?  // where the last one asked for is
  private var asks: UInt64 = 0  // files asked for so far
  private var wantedSubtitle: String?
  private var bufferedSent = -1.0
  private var triedCopy = false
  private var renewed = Date.distantPast
  private var renewals = 0
  private var lost = false  // the server went away mid-film
  private var gone = false
  private var ends = 0  // times it ended too soon, there, with the server up
  private var endedAt = 0.0
  private var asked = 0
  private var missed: [Int: Int] = [:]  // letters without a font, how often
  private var certificates: URL?  // the server's, see [ServerCheck]
  private var japanese = false  // trying the Japanese font for them
  private var said = Set<String>()  // some of it comes with every picture

  init?(url: String, headers: [String: String], registry: FlutterTextureRegistry) {
    guard let mpv = mpv_create() else { return nil }
    self.mpv = mpv
    self.url = url
    self.headers = headers
    self.registry = registry
    var options = [
      "config": "no", "terminal": "no", "input-default-bindings": "no",
      "vo": "libmpv", "ao": "audiounit", "audio-display": "no",
      "pause": "yes", "keep-open": "yes", "keep-open-pause": "no", "idle": "yes",
      "sid": "no",  // Honu says which, once it's open
      "sub-auto": "no", "audio-file-auto": "no",
      // A phone's memory: seconds of a big film, minutes of most.
      "cache": "yes", "demuxer-max-bytes": "96MiB", "demuxer-max-back-bytes": "32MiB",
      "network-timeout": "30",
      "stream-lavf-o": "reconnect=1,reconnect_delay_max=7",
      "user-agent": "Honu",
      "tls-verify": "yes",
      // Only what Honu tells the server it plays (jellyfin_types.dart, and
      // sounds a file brings along): the hundreds of rare decoders are where
      // crafted files find holes. "-": nothing else.
      "vd": "h264,hevc,libdav1d,av1,vp9,vp8,mpeg2video,mpeg4,vc1,msmpeg4,wmv3,mjpeg,png,-",
      "ad":
        "aac,aac_fixed,aac_latm,mp3float,mp3,ac3,ac3_fixed,eac3,dca,truehd,mlp,flac,opus,libopus,"
        + "vorbis,alac,mp2float,mp2,wmav2,wmapro,pcm_s16le,pcm_s24le,pcm_s32le,pcm_s16be,"
        + "pcm_s24be,pcm_f32le,pcm_u8,pcm_bluray,pcm_dvd,-",
    ]
    #if targetEnvironment(simulator)
      options["hwdec"] = "no"  // no OpenGL here
    #else
      options["hwdec"] = "videotoolbox"
    #endif
    for (name, value) in options {
      let code = mpv_set_option_string(mpv, name, value)
      if code < 0 { NSLog("[mpv] %@: %@", name, String(cString: mpv_error_string(code))) }
    }
    guard mpv_initialize(mpv) >= 0, let picture = MpvPicture(mpv) else {
      mpv_terminate_destroy(mpv)
      return nil
    }
    self.picture = picture
    // Added one by one: a list's commas would split Jellyfin's header.
    for (name, value) in headers {
      MpvPlayer.run(mpv, ["change-list", "http-header-fields", "append", "\(name): \(value)"])
    }
    textureId = registry.register(picture)
    let id = textureId
    picture.onFrame = { [weak registry] in
      DispatchQueue.main.async { registry?.textureFrameAvailable(id) }
    }
    mpv_request_log_messages(mpv, "info")
    mpv_observe_property(mpv, 0, "video-out-params", MPV_FORMAT_NODE)
    mpv_observe_property(mpv, 0, "paused-for-cache", MPV_FORMAT_FLAG)
    mpv_observe_property(mpv, 0, "eof-reached", MPV_FORMAT_FLAG)
    mpv_observe_property(mpv, 0, "demuxer-cache-time", MPV_FORMAT_DOUBLE)
    mpv_set_wakeup_callback(
      mpv,
      { context in
        let player = Unmanaged<MpvPlayer>.fromOpaque(context!).takeUnretainedValue()
        player.work.async { player.readEvents() }
      }, Unmanaged.passRetained(self).toOpaque())  // released in close()
    let center = NotificationCenter.default
    observers = [
      center.addObserver(
        forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.away = true },
      center.addObserver(
        forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
      ) { [weak self] _ in
        guard let self = self, self.away else { return }
        self.away = false
        self.work.async {
          if self.text("hwdec-current") ?? "no" != "no" { self.renewDecoder() }
        }
      },
    ]
  }

  /// Opens the film (its events have somewhere to go by now).
  func start() {
    guard url.lowercased().hasPrefix("https:") else {
      return work.async { MpvPlayer.run(self.mpv, ["loadfile", self.url]) }
    }
    ServerCheck.run(url) { [weak self] file in
      self?.work.async {
        guard let self = self, !self.gone, let file = file else {
          if let file = file { try? FileManager.default.removeItem(at: file) }
          self?.tell("error", ["message": "no server there that iOS trusts"])
          return
        }
        self.certificates = file
        mpv_set_property_string(self.mpv, "tls-ca-file", file.path)
        MpvPlayer.run(self.mpv, ["loadfile", self.url])
      }
    }
  }

  func set(_ name: String, _ value: String) {
    work.async { mpv_set_property_string(self.mpv, name, value) }
  }

  func pausedBySystem() {
    set("pause", "yes")
    onEvent?("playing", ["on": false])
  }

  func seek(_ seconds: Double) {
    work.async {
      self.target = seconds
      self.jumps += 1
      if MpvPlayer.run(self.mpv, ["seek", "\(seconds)", "absolute+exact"]) < 0 {
        self.jumps -= 1
        if self.jumps == 0 { self.target = nil }
      }
    }
  }

  /// Where it is, in seconds; where it's going, during a jump.
  func position(_ reply: @escaping (Double) -> Void) {
    work.async {
      let at = self.target ?? self.number("time-pos") ?? 0
      DispatchQueue.main.async { reply(at) }
    }
  }

  /// The file's [track]th of a kind (mpv counts from 1), or none.
  func pick(_ kind: String, _ track: Int?) {
    work.async {
      let value = track.map { "\($0 + 1)" } ?? "no"
      if kind == "sid" {
        self.dropFile()
        self.wantedSubtitle = value
      }
      mpv_set_property_string(self.mpv, kind, value)
    }
  }

  func subtitleFile(_ url: String) {
    work.async {
      self.dropFile()
      self.wantedSubtitle = nil
      self.wantedFile = url
      self.asks += 1
      // It comes over the network: the film plays on meanwhile.
      MpvPlayer.withArgs(["sub-add", url, "select"]) {
        _ = mpv_command_async(self.mpv, self.asks, $0)
      }
    }
  }

  private func dropFile() {
    missed = [:]
    if japanese { font("") }
    japanese = false
    if let file = file { MpvPlayer.run(mpv, ["sub-remove", "\(file)"]) }
    file = nil
  }

  /// A new font loses the lines mpv has read: it reads them again when the
  /// track goes off and on.
  private func font(_ style: String) {
    let track = text("sid") ?? "no"
    mpv_set_property_string(mpv, "sid", "no")
    mpv_set_property_string(mpv, "sub-ass-style-overrides", style)
    mpv_set_property_string(mpv, "sid", track)
  }

  /// For Honu's log.
  func describe(_ reply: @escaping (String) -> Void) {
    work.async {
      let names = [
        "aid", "sid", "track-list/count", "video-format", "hwdec-current", "audio-codec-name",
        "video-params/pixelformat", "video-params/hw-pixelformat", "video-params/colormatrix",
        "video-params/colorlevels", "video-params/gamma",
        "current-tracks/video/dolby-vision-profile", "video-out-params/w",
        "video-out-params/h", "container-fps", "frame-drop-count", "decoder-frame-drop-count",
        "current-ao",
      ]
      let text = names.map { "\($0)=\(self.text($0) ?? "-")" }.joined(separator: " ")
      DispatchQueue.main.async { reply(text) }
    }
  }

  func close() {
    guard !closed else { return }
    closed = true
    onEvent = nil
    observers.forEach { NotificationCenter.default.removeObserver($0) }
    registry.unregisterTexture(textureId)
    mpv_set_wakeup_callback(mpv, nil, nil)
    // The picture goes first, then mpv itself, which can take a moment.
    picture.close {
      self.work.async {
        self.gone = true
        mpv_terminate_destroy(self.mpv)
        if let file = self.certificates { try? FileManager.default.removeItem(at: file) }
        Unmanaged.passUnretained(self).release()
      }
    }
  }

  // MARK: What mpv says (on [work])

  private func readEvents() {
    while true {
      guard let event = mpv_wait_event(mpv, 0)?.pointee, event.event_id != MPV_EVENT_NONE else {
        return
      }
      switch event.event_id {
      case MPV_EVENT_FILE_LOADED:
        loaded = true
        checkReady()
      case MPV_EVENT_PLAYBACK_RESTART:
        jumps = 0
        target = nil
        if lost {
          if text("eof-reached") == "yes" {
            ended()
          } else {
            lost = false
            tell("buffering", ["on": false])
          }
        }
      case MPV_EVENT_END_FILE:
        let end = event.data.assumingMemoryBound(to: mpv_event_end_file.self).pointee
        if end.reason == MPV_END_FILE_REASON_ERROR {
          tell("error", ["message": String(cString: mpv_error_string(end.error))])
        }
      case MPV_EVENT_SEEK:
        break
      case MPV_EVENT_COMMAND_REPLY:
        fileAdded(event.error, event.reply_userdata)
      case MPV_EVENT_PROPERTY_CHANGE:
        changed(event.data.assumingMemoryBound(to: mpv_event_property.self).pointee)
      case MPV_EVENT_LOG_MESSAGE:
        let message = event.data.assumingMemoryBound(to: mpv_event_log_message.self).pointee
        let words = String(cString: message.text).trimmingCharacters(in: .whitespacesAndNewlines)
        let line = "\(String(cString: message.prefix)): \(words)"
        // (It can end without the app leaving the screen, too.)
        if line.contains("(invalid session") { renewDecoder() }
        if said.insert(line).inserted { tell("log", ["text": line]) }
        // Chinese and Japanese: iOS offers PingFang, which mpv can't read, and
        // looking again with every picture holds the film up. Hiragino has the
        // Japanese ones; Honu draws the rest itself.
        if let at = line.range(of: "fallback with glyph 0x"),
          let letter = Int(line[at.upperBound...].prefix { $0.isHexDigit }, radix: 16),
          (0x3400...0x9FFF).contains(letter)
        {
          // (Once is nothing: next to Korean, mpv finds them in its font.)
          missed[letter, default: 0] += 1
          if missed[letter]! >= 5 {
            missed = [:]
            if japanese { tell("unreadable") }
            japanese = true
            font("FontName=Hiragino Sans")
          }
        }
      default: break
      }
    }
  }

  private func changed(_ property: mpv_event_property) {
    guard let data = property.data else { return }
    let flag = { data.assumingMemoryBound(to: CInt.self).pointee != 0 }
    switch String(cString: property.name) {
    case "video-out-params":
      let turned = (number("video-out-params/rotate") ?? 0).truncatingRemainder(dividingBy: 180) != 0
      guard let w = number("video-out-params/dw"), let h = number("video-out-params/dh") else {
        return
      }
      size = turned ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
      picture.resize(size)
      checkReady()
      copyIfSoftware()
    case "paused-for-cache":
      if ready && !lost { tell("buffering", ["on": flag()]) }
    case "eof-reached":
      if ready && flag() { ended() }
    case "demuxer-cache-time":
      let until = data.assumingMemoryBound(to: Double.self).pointee
      if ready && abs(until - bufferedSent) >= 1 {
        bufferedSent = until
        tell("buffered", ["until": until])
      }
    default: break
    }
  }

  /// The end, or only the end of what came: a phone that lost its connection
  /// waits for the server and goes on, instead of calling the film watched.
  private func ended() {
    let at = target ?? number("time-pos") ?? 0
    if abs(at - endedAt) > 1 { (ends, endedAt) = (0, at) }
    if url.hasPrefix("http"), ends < 2, at < (number("duration") ?? 0) - 10 {
      if !lost { tell("buffering", ["on": true]) }
      lost = true
      asked += 1
      return goOn(from: at, asked)
    }
    (lost, target, jumps) = (false, nil, 0)
    tell("completed")
  }

  /// Asks until the server really has the film again: a proxy in front of a
  /// server that's starting answers too. Refused for good: an error.
  private func goOn(from at: Double, _ mine: Int, refused: Int = 0) {
    var request = URLRequest(url: URL(string: url)!, timeoutInterval: 5)
    headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
    request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
    URLSession.shared.dataTask(with: request) { [weak self] _, response, _ in
      let status = (response as? HTTPURLResponse)?.statusCode ?? 0
      let back = (200..<300).contains(status)
      self?.work.asyncAfter(deadline: .now() + (back ? 0 : 3)) {
        guard let self = self, self.lost, self.asked == mine, !self.gone else { return }
        if !back {
          let no = [401, 403, 404].contains(status) ? refused + 1 : 0
          if no < 10 { return self.goOn(from: at, mine, refused: no) }
          return self.tell("error", ["message": "The server stopped sending this (\(status))."])
        }
        self.ends += 1
        MpvPlayer.run(self.mpv, ["seek", "\(at)", "absolute+exact"])
      }
    }.resume()
  }

  /// Open once its length and picture are known (a film without a picture:
  /// once it's loaded).
  private func checkReady() {
    guard loaded, !ready, size != .zero || text("vid") == "no" else { return }
    ready = true
    tell(
      "ready",
      [
        "duration": number("duration") ?? 0, "width": Double(size.width),
        "height": Double(size.height),
      ])
  }

  /// Apple's decoder can refuse to hand over a picture straight (some
  /// 10-bit film): then copied, still far cheaper than decoding in software.
  private func copyIfSoftware() {
    #if !targetEnvironment(simulator)
      let codec = text("video-format") ?? ""
      if !triedCopy, ["h264", "hevc"].contains(codec), text("hwdec-current") ?? "no" == "no" {
        triedCopy = true
        mpv_set_property_string(mpv, "hwdec", "videotoolbox-copy")
      }
    #endif
  }

  /// iOS ends Apple's decoder when the phone locks or another app is up. mpv
  /// would go on in software without the pictures before it: a gray film until
  /// the next whole one. A new decoder starts from the whole one before.
  private func renewDecoder() {
    guard ready, !gone, !lost, text("eof-reached") != "yes",
      let decoder = text("hwdec"), decoder != "no",
      // A decoder that keeps failing: software, in the end.
      Date().timeIntervalSince(renewed) > 1, renewals < 20,
      let at = target ?? number("time-pos")
    else { return }
    renewed = Date()
    renewals += 1
    mpv_set_property_string(mpv, "hwdec", "no")
    mpv_set_property_string(mpv, "hwdec", decoder)
    MpvPlayer.run(mpv, ["seek", "\(at)", "absolute+exact"])
  }

  private func fileAdded(_ error: CInt, _ ask: UInt64) {
    guard let url = wantedFile else { return }
    guard error >= 0 else {
      return tell("log", ["text": "subtitle file: \(String(cString: mpv_error_string(error)))"])
    }
    let count = Int(number("track-list/count") ?? 0)
    let added = (0..<count).filter {
      text("track-list/\($0)/type") == "sub" && text("track-list/\($0)/external") == "yes"
    }
    // Two picked quickly can come in either order, or the last not at all:
    // an earlier one never shows.
    let wanted =
      ask == asks
      ? added.last { text("track-list/\($0)/external-filename") == url } ?? added.last
      : added.first { file != nil && number("track-list/\($0)/id").map { Int64($0) } == file }
    file = wanted.flatMap { number("track-list/\($0)/id") }.map { Int64($0) }
    let others = added.filter { $0 != wanted }.compactMap { number("track-list/\($0)/id") }
    for other in others { MpvPlayer.run(mpv, ["sub-remove", "\(Int64(other))"]) }
    if !others.isEmpty, let file = file {
      mpv_set_property_string(mpv, "sid", "\(file)")
    }
    // Another was picked while this one was on its way.
    if let wanted = wantedSubtitle {
      dropFile()
      mpv_set_property_string(mpv, "sid", wanted)
    }
  }

  private func tell(_ name: String, _ values: [String: Any] = [:]) {
    DispatchQueue.main.async { self.onEvent?(name, values) }
  }

  private func number(_ name: String) -> Double? {
    var value = 0.0
    return mpv_get_property(mpv, name, MPV_FORMAT_DOUBLE, &value) >= 0 ? value : nil
  }

  private func text(_ name: String) -> String? {
    guard let value = mpv_get_property_string(mpv, name) else { return nil }
    defer { mpv_free(value) }
    return String(cString: value)
  }

  // MARK: Commands

  private static func withArgs(
    _ args: [String], _ body: (UnsafeMutablePointer<UnsafePointer<CChar>?>) -> Void
  ) {
    let words = args.map { strdup($0) }
    defer { words.forEach { free($0) } }
    var list = words.map { UnsafePointer($0) } + [nil]
    list.withUnsafeMutableBufferPointer { body($0.baseAddress!) }
  }

  @discardableResult
  private static func run(_ mpv: OpaquePointer, _ args: [String]) -> CInt {
    var code: CInt = 0
    withArgs(args) { code = mpv_command(mpv, $0) }
    if code < 0 { NSLog("[mpv] %@: %@", args[0], String(cString: mpv_error_string(code))) }
    return code
  }
}
