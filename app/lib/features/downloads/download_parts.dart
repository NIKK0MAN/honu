// Downloads, for the phone's pages and the desktop's: the pod's button and its
// mark, what can be done with something saved, and opening it.
import 'package:material_ui/material_ui.dart';

import '../../core/downloads.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../phone/phone_menu.dart';
import '../../ui/blurhash.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/message.dart';
import '../../ui/pod.dart';
import '../../ui/sheet.dart';
import '../../ui/theme.dart';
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
  void remove() {
    for (final i in items) {
      downloads.remove(i.id);
    }
  }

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
          act: remove,
          danger: false,
        )
      : (
          icon: HonuIcons.download,
          label: 'Download to this $deviceWord',
          act: () => downloads.add(jf, items),
          danger: false,
        );
}

/// One on its way, in words.
String downloadState(Download d) => d.failed
    ? 'Didn’t finish'
    : switch (d.progress) {
        null => 'Waiting',
        final p => 'Downloading · ${(p * 100).round()}%',
      };

typedef _SheetRow = ({
  HonuIcons icon,
  String label,
  String? value,
  VoidCallback act,
});

/// The desktop's sheet of [rows]: picking one closes it.
Future<void> _sheet(
  BuildContext context, {
  required String eyebrow,
  required String title,
  required List<_SheetRow> rows,
  String? tint,
}) => showHonuSheet<void>(
  context,
  Builder(
    builder: (sheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        HonuSheetHeader(eyebrow: eyebrow, title: title),
        if (!isCompactSheet(sheet)) const SizedBox(height: 16),
        for (final (i, r) in rows.indexed)
          HonuSheetRow(
            label: r.label,
            icon: r.icon,
            value: r.value,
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

/// The desktop: which of [series]' [seasons] to save (an episode has it in
/// its own menu).
Future<void> showSeasonDownloads(
  BuildContext context,
  Jellyfin jf,
  MediaItem series,
  List<MediaItem> seasons,
) => _sheet(
  context,
  eyebrow: series.title,
  title: 'Download to this $deviceWord',
  tint: series.artBlurHash,
  rows: [
    for (final s in seasons)
      (
        icon: HonuIcons.download,
        label: s.name,
        value: switch (downloads.all
            .where((d) => d.item.raw['SeasonId'] == s.id)
            .length) {
          0 => null,
          final n => '$n here',
        },
        act: () async {
          try {
            downloads.add(jf, await jf.episodes(series.id, s.id));
          } on JellyfinException {
            if (!context.mounted) return;
            await showHonuSheet<void>(
              context,
              const HonuMessage(
                icon: HonuIcons.alert,
                compact: true,
                title: 'Couldn’t download',
                body: 'Check the connection and try again.',
              ),
            );
          }
        },
      ),
  ],
);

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
    String line(MediaItem e) =>
        'S${e.parentIndexNumber ?? '?'} E${e.indexNumber ?? '?'} · ${e.name}';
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
      rows: [
        for (final e in episodes)
          (
            icon: HonuIcons.play,
            label: line(e),
            value: null,
            act: () => play(e),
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

  /// The playlist [items] are, if so (it shows offline as saved).
  final MediaItem? from;
  final VoidCallback? onPressed;

  /// The ring's and mark's colour; the pod's icons' if none.
  final Color? color;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: downloads,
    builder: (context, _) {
      final saved = [for (final i in items) downloads.of(i.id)];
      final here = items.isNotEmpty && saved.every((d) => d?.done == true);
      final coming = saved.any((d) => d != null && !d.done);
      // All of them together: each saved one whole, the rest as far as
      // they've come.
      final progress = items.isEmpty
          ? 0.0
          : saved.fold(0.0, (sum, d) => sum + (d?.progress ?? 0)) /
                items.length;
      return PodButton(
        icon: HonuIcons.download,
        face: here || coming
            ? DownloadMark(
                progress: here ? 1 : progress,
                // As the pod's other icons.
                color: color ?? context.colors.textPrimary,
              )
            : null,
        semanticLabel: here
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
              final title = here ? 'On this $deviceWord' : 'Downloading';
              final art = items.first.isTrack
                  ? items.first.artBlurHash
                  : items.first.blurHash(items.first.poster);
              if (phoneLayout) {
                showPhoneMenu(
                  context,
                  eyebrow: items.first.title,
                  title: title,
                  art: art,
                  items: [phoneDownloadRow(jellyfin, items)],
                );
                return;
              }
              final choice = downloadChoice(jellyfin, items);
              _sheet(
                context,
                eyebrow: items.first.title,
                title: title,
                tint: art,
                rows: [
                  (
                    icon: choice.icon,
                    label: choice.label,
                    value: null,
                    act: choice.act,
                  ),
                ],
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
  const DownloadMark({super.key, required this.progress, required this.color});

  /// 0–1; 1: here.
  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _MarkPainter(progress, color, context.colors.ground),
  );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.progress, this.color, this.cut);
  final double progress;
  final Color color, cut;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2, c = size.center(Offset.zero);
    if (progress >= 1) {
      canvas.drawCircle(c, r, Paint()..color = color);
      final arrow = Paint()
        ..color = cut
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.22
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas
        ..drawLine(c.translate(0, -r * 0.5), c.translate(0, r * 0.45), arrow)
        ..drawPath(
          Path()
            ..moveTo(c.dx - r * 0.42, c.dy + r * 0.05)
            ..lineTo(c.dx, c.dy + r * 0.47)
            ..lineTo(c.dx + r * 0.42, c.dy + r * 0.05),
          arrow,
        );
      return;
    }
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
      old.progress != progress || old.color != color || old.cut != cut;
}
