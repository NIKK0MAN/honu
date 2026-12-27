// Downloads, for the phone's pages and the desktop's: the pod's button and its
// mark, what can be done with something saved, and opening it.
import 'package:material_ui/material_ui.dart';

import '../../core/downloads.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../phone/phone_menu.dart';
import '../../ui/blurhash.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/pod.dart';
import '../../ui/sheet.dart';
import '../../ui/theme.dart';
import '../note.dart';
import '../open_page.dart';
import '../playback/open_item.dart';
import '../player/player_page.dart';

void openDownloads(BuildContext context, Jellyfin jf) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => downloadsPage(jf)));

/// This device's copy of [items]: save them, or (saved or on their way)
/// delete them again.
({HonuIcons icon, String label, VoidCallback act, bool danger}) downloadChoice(
  Jellyfin jf,
  List<MediaItem> items,
) {
  final saved = [for (final i in items) downloads.of(i.id)];
  final here = items.isNotEmpty && saved.every((d) => d?.done == true);
  final coming = saved.any((d) => d != null && !d.done);
  void remove() => downloads.removeAll([for (final i in items) i.id]);

  // Those already here stay (one may have arrived since this was drawn).
  void stop() => downloads.removeAll([
    for (final i in items)
      if (downloads.of(i.id)?.done == false) i.id,
  ]);

  return here
      ? (
          icon: HonuIcons.del,
          label: 'Delete from this $deviceWord',
          act: remove,
          danger: true,
        )
      : coming
      ? (
          icon: HonuIcons.del,
          label: 'Stop downloading',
          act: stop,
          danger: false,
        )
      : (
          icon: HonuIcons.download,
          label: 'Download to this $deviceWord',
          act: () => downloads.add(jf, items),
          danger: false,
        );
}

/// Saves [album]'s (or playlist's) songs, asking the server which they are.
Future<void> downloadAlbum(
  BuildContext context,
  Jellyfin jf,
  MediaItem album,
) async {
  try {
    downloads.add(jf, await jf.tracks(album), from: album);
  } on JellyfinException {
    if (context.mounted) await couldNotDownload(context);
  }
}

Future<void> couldNotDownload(BuildContext context) => showNote(
  context,
  eyebrow: 'Download',
  title: 'Couldn’t download',
  body: 'Check the connection and try again.',
);

/// One on its way, in words.
String downloadState(Download d) =>
    d.problem ??
    switch (d.progress) {
      null => 'Waiting',
      final p => 'Downloading · ${(p * 100).round()}%',
    };

typedef _SheetRow = ({
  HonuIcons icon,
  String label,
  String? value,
  VoidCallback act,
  bool danger,
});

/// The desktop's sheet of [rows], kept current while downloads go on: picking
/// one closes it.
Future<void> _sheet(
  BuildContext context, {
  required String eyebrow,
  required String title,
  required List<_SheetRow> Function() rows,
  String? tint,
}) => showHonuSheet<void>(
  context,
  ListenableBuilder(
    listenable: downloads,
    builder: (sheet, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        HonuSheetHeader(eyebrow: eyebrow, title: title),
        if (!isCompactSheet(sheet)) const SizedBox(height: 16),
        for (final (i, r) in rows().indexed)
          HonuSheetRow(
            label: r.label,
            icon: r.icon,
            value: r.value,
            danger: r.danger,
            autofocus: i == 0,
            onSelect: () {
              Navigator.of(sheet).pop();
              r.act();
            },
          ),
      ],
    ),
  ),
  tint: blurHashColour(tint),
);

/// Episodes chosen to download, by id: from any of a show's seasons.
typedef Picks = Map<String, MediaItem>;

/// Whether [e] can still be chosen (not here or on its way).
bool canPick(MediaItem e) => downloads.of(e.id) == null;

extension PickEpisodes on Picks {
  void toggle(MediaItem e) {
    if (canPick(e) && remove(e.id) == null) this[e.id] = e;
  }

  bool hasAll(List<MediaItem> episodes) =>
      episodes.where(canPick).every((e) => containsKey(e.id));

  /// Every one of [episodes], or none of them once all are chosen.
  void toggleAll(List<MediaItem> episodes) {
    final all = hasAll(episodes);
    for (final e in episodes.where(canPick)) {
      all ? remove(e.id) : this[e.id] = e;
    }
  }

  /// What the button that downloads them says.
  String get label => isEmpty
      ? 'Choose episodes'
      : 'Download $length episode${length == 1 ? '' : 's'}';

  /// Saves them, in the show's order.
  void download(Jellyfin jf) {
    int at(MediaItem e) =>
        (e.parentIndexNumber ?? 0) * 10000 + (e.indexNumber ?? 0);
    downloads.add(jf, values.toList()..sort((a, b) => at(a) - at(b)));
  }
}

/// Under the button that downloads what's picked: the page fades to its own
/// colour, so the button reads over whatever is scrolled there.
class PickFade extends StatelessWidget {
  const PickFade({super.key, required this.height});
  final double height;

  @override
  Widget build(BuildContext context) {
    final ground = context.colors.ground;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      height: height,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: const Alignment(0, 0.4),
              colors: [ground.withValues(alpha: 0), ground],
            ),
          ),
        ),
      ),
    );
  }
}

/// The download of the song or episode [id], if it has one: a ring while it
/// comes, then the saved mark. Keeps itself current.
class SavedMark extends StatelessWidget {
  const SavedMark(this.id, {super.key, required this.size, this.color});
  final String id;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: downloads,
    builder: (context, _) => switch (downloads.of(id)) {
      null => const SizedBox.shrink(),
      final d => SizedBox.square(
        dimension: size,
        child: DownloadMark(
          progress: d.done ? 1 : d.progress ?? 0,
          color: color ?? context.colors.accentSage,
        ),
      ),
    },
  );
}

/// Opens saved [items] (one group: an album's songs, a series' episodes,
/// a film or book) as Downloads does; [offline]: plays or opens it at
/// once, since its page can't load.
Future<void> openSaved(
  BuildContext context,
  Jellyfin jf,
  List<Download> items, {
  required bool offline,
}) async {
  final first = items.first.item;
  if (!items.first.done) return;
  // An album opens its page, online or not (offline it lists what's
  // saved here), with its cover and colour from a song's record.
  if (first.isTrack) {
    return openItem(context, jf, Downloads.albumOf(first));
  }
  // Online: its page, to choose what to do (play, shuffle, an episode).
  // Offline the pages can't load, so it plays (or opens) at once.
  if (!offline) {
    return openItem(
      context,
      jf,
      first.isEpisode
          ? MediaItem({
              'Id': first.seriesId,
              'Type': 'Series',
              'Name': first.title,
            })
          : first,
    );
  }
  if (first.isBook) {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => readerPage(jf, first)));
  } else if (items.length == 1) {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerPage(jellyfin: jf, item: first),
      ),
    );
  } else {
    // Offline: its saved episodes, to pick from.
    final seasons = {for (final d in items) d.item.parentIndexNumber};
    String line(MediaItem e) => [
      if (seasons.length > 1) 'S${e.parentIndexNumber ?? '?'} ',
      'E${e.indexNumber ?? '?'} · ${e.name}',
    ].join();
    void play(MediaItem e) => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerPage(jellyfin: jf, item: e),
      ),
    );
    final episodes = Downloads.inOrder(items);
    if (phoneLayout) {
      return showPhoneMenu(
        context,
        eyebrow: 'On this $deviceWord',
        title: first.title,
        art: first.blurHash(first.poster),
        items: [
          for (final e in episodes)
            PhoneMenuItem(HonuIcons.play, line(e), () => play(e)),
        ],
      );
    }
    await _sheet(
      context,
      eyebrow: 'On this $deviceWord',
      title: first.title,
      tint: first.blurHash(first.poster),
      rows: () => [
        for (final e in episodes)
          (
            icon: HonuIcons.play,
            label: line(e),
            value: null,
            act: () => play(e),
            danger: false,
          ),
      ],
    );
  }
}

/// The pod's download button (Figma M03 · M11): saves [items] to this
/// device; lit once they're here, when a tap offers to delete them.
/// [onPressed] replaces the download (a series: pick episodes first).
class DownloadButton extends StatelessWidget {
  const DownloadButton({
    super.key,
    required this.jellyfin,
    required this.items,
    this.onPressed,
    this.color,
    this.from,
  });
  final Jellyfin jellyfin;
  final List<MediaItem> items;

  /// The album or playlist [items] are, if so (a playlist shows offline as
  /// saved); or a series, whose episodes chosen so far are shown.
  final MediaItem? from;
  final VoidCallback? onPressed;

  /// The ring's and mark's colour; the pod's icons' if none.
  final Color? color;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: downloads,
    builder: (context, _) {
      final series = from?.isSeries == true;
      final saved = [
        if (series)
          ...downloads.all.where((d) => d.item.seriesId == from!.id)
        else
          for (final i in items) downloads.of(i.id),
      ];
      final here = saved.isNotEmpty && saved.every((d) => d?.done == true);
      final coming = saved.any((d) => d != null && !d.done);
      // All of them together: each saved one whole, the rest as far as
      // they've come.
      final progress = saved.isEmpty
          ? 0.0
          : saved.fold(0.0, (sum, d) => sum + (d?.progress ?? 0)) /
                saved.length;
      return PodButton(
        icon: HonuIcons.download,
        face: here || coming
            ? DownloadMark(
                progress: here ? 1 : progress,
                // As the pod's other icons.
                color: color ?? context.colors.textPrimary,
              )
            : null,
        semanticLabel: series && here
            ? 'Episodes on this $deviceWord. Download more'
            : series && coming
            ? 'Downloading episodes. Download more'
            : here
            ? 'Downloaded. Delete from this $deviceWord'
            : coming
            ? 'Downloading. Stop'
            : 'Download to this $deviceWord',
        selected: here || coming,
        onPressed:
            onPressed ??
            () {
              if (!here && !coming) {
                return downloads.add(jellyfin, items, from: from);
              }
              final name = from?.title ?? items.first.title;
              final title = here ? 'On this $deviceWord' : 'Downloading';
              final art = items.first.isTrack
                  ? items.first.artBlurHash
                  : items.first.blurHash(items.first.poster);
              if (phoneLayout) {
                showPhoneMenu(
                  context,
                  eyebrow: name,
                  title: title,
                  art: art,
                  items: [phoneDownloadRow(jellyfin, items)],
                );
                return;
              }
              _sheet(
                context,
                eyebrow: name,
                title: title,
                tint: art,
                rows: () {
                  final choice = downloadChoice(jellyfin, items);
                  return [
                    (
                      icon: choice.icon,
                      label: choice.label,
                      value: null,
                      act: choice.act,
                      danger: choice.danger,
                    ),
                  ];
                },
              );
            },
      );
    },
  );
}

/// A download's state in one mark (sized by its box): a ring filling in
/// [color] while it comes, then a filled circle with a down arrow once it's
/// here.
class DownloadMark extends StatelessWidget {
  const DownloadMark({
    super.key,
    required this.progress,
    required this.color,
    this.arrow = false,
  });

  /// 0–1; 1: here.
  final double progress;
  final Color color;

  /// The arrow in the ring too, where nothing else says what it is.
  final bool arrow;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _MarkPainter(progress, color, context.colors.ground, arrow),
  );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.progress, this.color, this.cut, this.arrow);
  final bool arrow;
  final double progress;
  final Color color, cut;

  void _arrow(Canvas canvas, Offset c, double r, Color color) {
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.22
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas
      ..drawLine(c.translate(0, -r * 0.5), c.translate(0, r * 0.45), line)
      ..drawPath(
        Path()
          ..moveTo(c.dx - r * 0.42, c.dy + r * 0.05)
          ..lineTo(c.dx, c.dy + r * 0.47)
          ..lineTo(c.dx + r * 0.42, c.dy + r * 0.05),
        line,
      );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2, c = size.center(Offset.zero);
    if (progress >= 1) {
      canvas.drawCircle(c, r, Paint()..color = color);
      _arrow(canvas, c, r, cut);
      return;
    }
    if (arrow) _arrow(canvas, c, r * 0.8, color);
    final w = r * 0.24;
    final ring = Rect.fromCircle(center: c, radius: r - w / 2);
    canvas.drawArc(
      ring,
      0,
      6.2832,
      false,
      Paint()
        ..color = color.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w,
    );
    canvas.drawArc(
      ring,
      -1.5708,
      6.2832 * progress.clamp(0.0, 1.0),
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.cut != cut ||
      old.arrow != arrow;
}
