// Text subtitles Honu draws itself (so their style can be set): the
// server converts any text track to WebVTT, read here into timed cues.

/// One subtitle on screen from [start] to [end]. [italic] when the cue was
/// marked up in italics (dialogue off screen, songs).
typedef Cue = ({Duration start, Duration end, String text, bool italic});

/// Reads WebVTT (and SRT, which differs only in its header and commas).
List<Cue> parseCues(String source) {
  final cues = <Cue>[];
  final blocks = source.replaceAll('\r', '').split(RegExp(r'\n\s*\n'));
  final time = RegExp(
    r'(\d{1,4}:)?(\d{1,2}):(\d{2})[.,](\d{3})\s*-->\s*(\d{1,4}:)?(\d{1,2}):(\d{2})[.,](\d{3})',
  );
  Duration at(String? h, String m, String s, String ms) => Duration(
    hours: h == null ? 0 : int.parse(h.substring(0, h.length - 1)),
    minutes: int.parse(m),
    seconds: int.parse(s),
    milliseconds: int.parse(ms),
  );
  for (final block in blocks) {
    final lines = block.trim().split('\n');
    final i = lines.indexWhere(time.hasMatch);
    if (i < 0) continue;
    final m = time.firstMatch(lines[i])!;
    final raw = lines.skip(i + 1).join('\n');
    var text = raw
        .replaceAll(RegExp(r'<[^<>]*>'), '') // <i>, <b>, <c.x>, voice tags
        .replaceAll(RegExp(r'\{\\[^{}]*\}'), '') // leftover ASS overrides
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ')
        .trim();
    // TV captions mark a new speaker with >>: a dash when there are two.
    final speaker = RegExp(r'^>>+[ \t]*', multiLine: true);
    final two = speaker.allMatches(text).length > 1;
    text = text.replaceAll(speaker, two ? '- ' : '').trim();
    if (text.isEmpty) continue;
    cues.add((
      start: at(m[1], m[2]!, m[3]!, m[4]!),
      end: at(m[5], m[6]!, m[7]!, m[8]!),
      text: text,
      italic: raw.contains('<i>'),
    ));
  }
  cues.sort((a, b) => a.start.compareTo(b.start));
  return cues;
}

/// The cues showing at [position] (usually one; overlaps are stacked).
List<Cue> cuesAt(List<Cue> cues, Duration position) {
  // Binary search for the last cue starting at or before [position].
  var lo = 0, hi = cues.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (cues[mid].start <= position) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  final showing = <Cue>[];
  for (var i = lo - 1; i >= 0 && i >= lo - 8; i--) {
    final c = cues[i];
    if (c.end > position) showing.insert(0, c);
  }
  return showing;
}
