// Honu's own settings, in ~/.config/honu/settings.json:
// appearance per profile and per-device options. Audio and subtitle
// languages live on the Jellyfin account, so other apps share them.
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../layout_mode.dart';
import '../files.dart';

/// How Honu draws text subtitles, per profile.
enum SubtitleSize {
  small('Small', 38),
  medium('Medium', 48),
  large('Large', 60),
  extraLarge('Extra large', 74);

  const SubtitleSize(this.label, this.px);
  final String label;

  /// Text size on the 1080-tall TV canvas.
  final double px;
}

enum SubtitleColour {
  white('White'),
  yellow('Yellow');

  const SubtitleColour(this.label);
  final String label;
}

enum SubtitleBackground {
  shadow('Shadow'),
  box('Box'),
  none('None');

  const SubtitleBackground(this.label);
  final String label;
}

enum SubtitlePosition {
  bottom('Bottom'),
  raised('Raised');

  const SubtitlePosition(this.label);
  final String label;
}

/// The pictures at the top of the phone's Home, per profile.
enum HomeArt {
  backdrop('Backdrop'),
  poster('Poster');

  const HomeArt(this.label);
  final String label;
}

typedef SubtitleStyle = ({
  SubtitleSize size,
  SubtitleColour colour,
  SubtitleBackground background,
  SubtitlePosition position,
});

class HonuSettings extends ChangeNotifier {
  HonuSettings(this.dir);

  final Directory dir;
  File get _file => File('${dir.path}/settings.json');

  Map<String, dynamic>? _kept;

  /// Read once: the player alone asks for a dozen of these every redraw.
  Map<String, dynamic> _read() => _kept ??= readJson(_file);

  void _write(Map<String, dynamic> j) {
    writeWhole(_file, const JsonEncoder.withIndent('  ').convert(j));
    notifyListeners();
  }

  /// The profile in use; onboarding screens keep the last one's look.
  String? get activeUser => _read()['activeUser'] as String?;
  set activeUser(String? id) {
    if (id == activeUser) return;
    final j = _read();
    // Most recently used first (Who's watching lists profiles this way).
    final recent = [
      ?id,
      ...(j['recentUsers'] as List? ?? const []).cast<String>().where(
        (u) => u != id,
      ),
    ];
    _write(
      j
        ..['activeUser'] = id
        ..['recentUsers'] = recent,
    );
  }

  /// User ids, most recently used first.
  List<String> get recentUsers {
    final j = _read();
    final recent = (j['recentUsers'] as List? ?? const []).cast<String>();
    // Settings from before this list existed: the last profile in use.
    return recent.isEmpty ? [?j['activeUser'] as String?] : recent;
  }

  Map<String, dynamic> _profile(Map<String, dynamic> j) =>
      Map<String, dynamic>.from(
        // Same key as when saving (no profile yet: '').
        (j['profiles'] as Map?)?[activeUser ?? ''] as Map? ?? {},
      );

  T _pick<T extends Enum>(List<T> values, String key, T fallback) {
    final name = _profile(_read())[key];
    return values.where((v) => v.name == name).firstOrNull ?? fallback;
  }

  void _setProfile(String key, Object value) {
    final j = _read();
    final all = Map<String, dynamic>.from(j['profiles'] as Map? ?? {});
    all[activeUser ?? ''] = _profile(j)..[key] = value;
    _write(j..['profiles'] = all);
  }

  /// The sort a library page last used (per profile), by [key]: a library
  /// id, or a music library id and list ("id/albums").
  String? sortFor(String key) =>
      (_profile(_read())['sorts'] as Map?)?[key] as String?;

  void setSortFor(String key, String sort) {
    if (sortFor(key) == sort) return;
    final sorts = Map<String, dynamic>.from(
      _profile(_read())['sorts'] as Map? ?? {},
    );
    _setProfile('sorts', sorts..[key] = sort);
  }

  /// Music mode (phone, per profile): the Music tabs are the bottom bar and
  /// the app opens on For you.
  bool get musicMode => _profile(_read())['musicMode'] as bool? ?? false;
  set musicMode(bool v) => _setProfile('musicMode', v);

  HomeArt get homeArt => _pick(HomeArt.values, 'homeArt', HomeArt.backdrop);
  set homeArt(HomeArt v) => _setProfile('homeArt', v.name);

  // The book reader (Figma 13b), per profile: text size, line spacing,
  // page colour.
  double get readerScale =>
      (_profile(_read())['readerScale'] as num?)?.toDouble() ?? 1.0;
  set readerScale(double v) => _setProfile('readerScale', v);
  ReaderSpacing get readerSpacing =>
      _pick(ReaderSpacing.values, 'readerSpacing', ReaderSpacing.normal);
  set readerSpacing(ReaderSpacing v) => _setProfile('readerSpacing', v.name);
  ReaderPaper get readerPaper =>
      _pick(ReaderPaper.values, 'readerPaper', ReaderPaper.app);
  set readerPaper(ReaderPaper v) => _setProfile('readerPaper', v.name);

  /// Where you are in a book (per profile, on this device): chapter and how
  /// far into it (0–1).
  ({int chapter, double at, double done})? bookPlace(String bookId) {
    final p = (_profile(_read())['bookPlaces'] as Map?)?[bookId] as Map?;
    if (p == null) return null;
    return (
      chapter: (p['chapter'] as num?)?.toInt() ?? 0,
      at: (p['at'] as num?)?.toDouble() ?? 0,
      done: (p['done'] as num?)?.toDouble() ?? 0,
    );
  }

  void setBookPlace(String bookId, int chapter, double at, double done) {
    final places = Map<String, dynamic>.from(
      _profile(_read())['bookPlaces'] as Map? ?? {},
    );
    places[bookId] = {'chapter': chapter, 'at': at, 'done': done};
    _setProfile('bookPlaces', places);
  }

  SubtitleStyle get subtitleStyle => (
    size: _pick(SubtitleSize.values, 'subtitleSize', SubtitleSize.medium),
    colour: _pick(
      SubtitleColour.values,
      'subtitleColour',
      SubtitleColour.white,
    ),
    background: _pick(
      SubtitleBackground.values,
      'subtitleBackground',
      SubtitleBackground.shadow,
    ),
    position: _pick(
      SubtitlePosition.values,
      'subtitlePosition',
      SubtitlePosition.bottom,
    ),
  );

  set subtitleSize(SubtitleSize v) => _setProfile('subtitleSize', v.name);
  set subtitleColour(SubtitleColour v) => _setProfile('subtitleColour', v.name);
  set subtitleBackground(SubtitleBackground v) =>
      _setProfile('subtitleBackground', v.name);
  set subtitlePosition(SubtitlePosition v) =>
      _setProfile('subtitlePosition', v.name);

  /// Streaming quality cap for a server (bits per second; null = original).
  /// Per server per device: a slow link to one server says
  /// nothing about another.
  int? maxBitrate(String serverUrl) =>
      ((_read()['quality'] as Map?)?[serverUrl] as num?)?.toInt();

  void setMaxBitrate(String serverUrl, int? bitrate) {
    final j = _read();
    final all = Map<String, dynamic>.from(j['quality'] as Map? ?? {});
    all[serverUrl] = bitrate;
    _write(j..['quality'] = all);
  }

  /// GPU video decoding (VAAPI); off falls back to the CPU. Device-wide,
  /// read when Honu starts.
  bool get hardwareDecoding => _read()['hardwareDecoding'] as bool? ?? true;
  set hardwareDecoding(bool on) => _write(_read()..['hardwareDecoding'] = on);

  /// Have the server convert HDR films to SDR (tone-mapped there) instead
  /// of the player tone-mapping them, for a screen or GPU where that looks
  /// wrong. Device-wide.
  bool get hdrOnServer => _read()['hdrOnServer'] as bool? ?? false;
  set hdrOnServer(bool on) => _write(_read()..['hdrOnServer'] = on);

  /// Downloads may use cellular data (on an iPhone); off, they wait for
  /// Wi-Fi. Device-wide.
  bool get downloadOnCellular => _read()['downloadOnCellular'] as bool? ?? true;
  set downloadOnCellular(bool on) =>
      _write(_read()..['downloadOnCellular'] = on);

  /// Honu's own volume on this device (desktop, PL-14), 0 to 1.
  double get volume =>
      ((_read()['volume'] as num?)?.toDouble() ?? 1).clamp(0.0, 1.0);
  set volume(double v) => _write(_read()..['volume'] = v);

  /// TV or desktop layout on this device; applies at launch.
  LayoutChoice get layout =>
      LayoutChoice.values.asNameMap()[_read()['layout']] ?? LayoutChoice.auto;
  set layout(LayoutChoice v) => _write(_read()..['layout'] = v.name);
}

enum ReaderSpacing {
  compact('Compact', 1.35),
  normal('Normal', 1.6),
  relaxed('Relaxed', 1.9);

  const ReaderSpacing(this.label, this.height);
  final String label;
  final double height;
}

enum ReaderPaper {
  app('Match app'),
  paper('Paper'),
  dark('Dark');

  const ReaderPaper(this.label);
  final String label;
}
