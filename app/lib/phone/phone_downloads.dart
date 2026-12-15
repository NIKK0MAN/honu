// Figma M14 · Downloads: what's saved on this phone, grouped (a series'
// episodes, an album's songs), with what's still on its way. Opens from
// Home; works with no server (the art falls back to its colours).

import 'package:material_ui/material_ui.dart';

import '../core/downloads.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../features/books/reader_page.dart';
import '../features/player/player_page.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_album.dart' show openPhoneAlbum;
import 'phone_details.dart';
import 'phone_menu.dart';
import '../ui/pod.dart';
import 'phone_ui.dart';

void openPhoneDownloads(BuildContext context, Jellyfin jf) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => PhoneDownloads(jellyfin: jf)));

enum _Kind { all, video, music, books }

class PhoneDownloads extends StatefulWidget {
  const PhoneDownloads({super.key, required this.jellyfin});
  final Jellyfin jellyfin;

  @override
  State<PhoneDownloads> createState() => _PhoneDownloadsState();
}

class _PhoneDownloadsState extends State<PhoneDownloads> {
  Jellyfin get _jf => widget.jellyfin;
  _Kind _kind = _Kind.all;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _jf.publicInfo().then(
      (_) {},
      onError: (Object _) => mounted ? setState(() => _offline = true) : null,
    );
  }

  static bool _video(MediaItem i) => !i.isTrack && !i.isBook;

  /// Done downloads in groups: a series' episodes and an album's songs
  /// together; anything still arriving on its own row.
  List<({String title, String line, List<Download> items})> _groups(
    List<Download> all,
  ) {
    final groups = <String, List<Download>>{};
    for (final d in all) {
      final i = d.item;
      final key = !d.done
          ? 'now ${i.id}'
          : i.isEpisode
          ? 'series ${i.seriesId ?? i.id}'
          : i.isTrack
          ? 'album ${i.albumId ?? i.id}'
          : i.id;
      (groups[key] ??= []).add(d);
    }
    return [
      for (final items in groups.values)
        () {
          final first = items.first.item;
          final size = byteSize(items.fold(0, (s, d) => s + d.bytes));
          final n = items.length;
          if (!items.first.done) {
            return (
              title: first.isEpisode
                  ? '${first.title} · '
                        'S${first.parentIndexNumber} E${first.indexNumber}'
                  : first.name,
              line: '',
              items: items,
            );
          }
          return first.isEpisode
              ? (
                  title: first.title,
                  line: '$n episode${n == 1 ? '' : 's'} · $size',
                  items: items,
                )
              : first.isTrack
              ? (
                  title: first.album ?? first.name,
                  line: 'Album · $n song${n == 1 ? '' : 's'} · $size',
                  items: items,
                )
              : first.isBook
              ? (
                  title: first.name,
                  line: ['Book', ?first.bookFormat, size].join(' · '),
                  items: items,
                )
              : (title: first.name, line: 'Film · $size', items: items);
        }(),
    ];
  }

  Future<void> _open(List<Download> items) async {
    final first = items.first.item;
    if (!items.first.done) return;
    // An album opens its page, online or not (offline it lists what's
    // saved here), with its cover and colour from a song's record.
    if (first.isTrack) {
      return openPhoneAlbum(
        context,
        _jf,
        MediaItem({
          'Id': first.albumId ?? first.id,
          'Type': 'MusicAlbum',
          'Name': first.album ?? first.name,
          'AlbumId': first.albumId,
          'AlbumPrimaryImageTag': first.raw['AlbumPrimaryImageTag'],
          'ImageBlurHashes': first.raw['ImageBlurHashes'],
          'AlbumArtist': first.raw['AlbumArtist'],
          'ProductionYear': first.raw['ProductionYear'],
        }),
      );
    }
    // Online: its page, to choose what to do (play, shuffle, an episode).
    // Offline the pages can't load, so it plays (or opens) at once.
    if (!_offline) {
      return openPhoneItem(
        context,
        _jf,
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
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ReaderPage(jellyfin: _jf, book: first),
        ),
      );
    } else if (items.length == 1) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerPage(jellyfin: _jf, item: first),
        ),
      );
    } else {
      // Offline: the episodes in order, the first one playing.
      final sorted = [for (final d in items) d.item]
        ..sort(
          (a, b) => ((a.parentIndexNumber ?? 0) * 1000 + (a.indexNumber ?? 0))
              .compareTo(
                (b.parentIndexNumber ?? 0) * 1000 + (b.indexNumber ?? 0),
              ),
        );
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerPage(jellyfin: _jf, item: sorted.first),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: ListenableBuilder(
        listenable: downloads,
        builder: (context, _) {
          final all = downloads.all
              .where(
                (d) => switch (_kind) {
                  _Kind.all => true,
                  _Kind.video => _video(d.item),
                  _Kind.music => d.item.isTrack,
                  _Kind.books => d.item.isBook,
                },
              )
              .toList();
          final groups = _groups(all);
          final used = downloads.usedBytes;
          return ListView(
            padding: EdgeInsets.fromLTRB(0, top + 8, 0, 200),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  spacing: 12,
                  children: [
                    PhoneIconButton(
                      icon: HonuIcons.back,
                      semanticLabel: 'Back',
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    if (_offline)
                      PhoneChip(
                        control: true,
                        label: 'Offline · downloads only',
                        icon: HonuIcons.wifiOff,
                        onPressed: () {},
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                child: Text(
                  'Downloads',
                  style: HonuPhoneText.title.copyWith(color: c.textPrimary),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 6, 24, 0),
                child: Text(
                  HonuText.label('${byteSize(used)} used on this phone'),
                  style: HonuPhoneText.meta.copyWith(color: c.textSecondary),
                ),
              ),
              const SizedBox(height: 20),
              PhoneTabsPill(
                tabs: const [
                  ('all', 'All'),
                  ('video', 'Video'),
                  ('music', 'Music'),
                  ('books', 'Books'),
                ],
                chosen: _kind.name,
                onChoose: (k) => setState(() => _kind = _Kind.values.byName(k)),
              ),
              const SizedBox(height: 16),
              if (groups.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Nothing saved yet. Films and episodes download from '
                    'their page; albums when you hold them in Music.',
                    style: HonuPhoneText.body.copyWith(color: c.textSecondary),
                  ),
                ),
              for (final g in groups)
                _Row(
                  jellyfin: _jf,
                  title: g.title,
                  line: g.line,
                  items: g.items,
                  onTap: () => _open(g.items),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.jellyfin,
    required this.title,
    required this.line,
    required this.items,
    required this.onTap,
  });
  final Jellyfin jellyfin;
  final String title, line;
  final List<Download> items;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final d = items.first, item = d.item;
    final square = item.isTrack;
    final tall = item.isBook;
    final image = item.isTrack
        ? item.cover
        : item.isEpisode && items.length > 1
        ? item.wideImage
        : tall
        ? item.poster
        : item.wideImage;
    final arriving = !d.done;
    final progress = d.progress;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      // Held: its menu, as everywhere (Figma M02c).
      onLongPress: () => showPhoneMenu(
        context,
        eyebrow: arriving ? 'Downloading' : line,
        title: title,
        art: item.isTrack ? item.artBlurHash : item.blurHash(image),
        items: [
          if (!arriving)
            PhoneMenuItem(
              item.isBook ? HonuIcons.book : HonuIcons.play,
              item.isBook
                  ? 'Read'
                  : items.length > 1 && item.isEpisode
                  ? 'Open'
                  : 'Play',
              onTap,
            ),
          null,
          phoneDownloadRow(jellyfin, [for (final x in items) x.item]),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
        child: Row(
          spacing: 12,
          children: [
            SizedBox(
              width: square ? 64 : (tall ? 44 : 96),
              height: 64,
              child: PhoneArt(
                jellyfin: jellyfin,
                item: item,
                image: image,
                width: 96,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HonuPhoneText.body.copyWith(color: c.textPrimary),
                  ),
                  Text(
                    HonuText.label(
                      arriving
                          ? (progress == null
                                ? 'Waiting'
                                : 'Downloading · ${(progress * 100).round()}%')
                          : line,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HonuPhoneText.meta.copyWith(
                      color: arriving ? c.accentSage : c.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            // Its ring while it comes (a group: all of them together), then
            // the saved mark.
            SizedBox.square(
              dimension: 20,
              child: DownloadMark(
                progress:
                    items.fold(
                      0.0,
                      (sum, x) => sum + (x.done ? 1 : x.progress ?? 0),
                    ) /
                    items.length,
                color: c.accentSage,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The pod's download button (Figma M03 · M11): saves [items] to this
/// phone; lit once they're here, when a tap offers to delete them.
/// [onPressed] replaces the download (a series: pick episodes first).
class PhoneDownloadButton extends StatelessWidget {
  const PhoneDownloadButton({
    super.key,
    required this.jellyfin,
    required this.items,
    this.onPressed,
    this.color,
  });
  final Jellyfin jellyfin;
  final List<MediaItem> items;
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
            ? 'Downloaded. Delete from this phone'
            : coming
            ? 'Downloading. Stop'
            : 'Download to this phone',
        selected: here || coming,
        onPressed:
            onPressed ??
            () {
              if (!here && !coming) {
                return downloads.add(jellyfin, items);
              }
              showPhoneMenu(
                context,
                eyebrow: items.first.title,
                title: here ? 'On this phone' : 'Downloading',
                art: items.first.isTrack
                    ? items.first.artBlurHash
                    : items.first.blurHash(items.first.poster),
                items: [phoneDownloadRow(jellyfin, items)],
              );
            },
      );
    },
  );
}

/// No server (offline, or it's down): said the same on every page that
/// needs one, with the way to what's saved here and a try again.
class PhoneOffline extends StatelessWidget {
  const PhoneOffline({
    super.key,
    required this.jellyfin,
    required this.onRetry,
  });
  final Jellyfin jellyfin;
  final VoidCallback onRetry;

  /// A failure that means the server can't be reached (not a bad answer).
  static bool means(Object e) =>
      e is JellyfinException && e.error == JellyfinError.unreachable;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      child: Column(
        // The icon and words centred over the buttons.
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: 8,
        children: [
          HonuIcon(HonuIcons.wifiOff, size: 28, color: c.textSecondary),
          const SizedBox(height: 4),
          Text(
            'Can’t reach the server',
            textAlign: TextAlign.center,
            style: HonuPhoneText.button.copyWith(color: c.textPrimary),
          ),
          Text(
            'What you’ve downloaded still plays and opens.',
            textAlign: TextAlign.center,
            style: HonuPhoneText.body.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: 12),
          PhoneButton(
            label: 'Downloads',
            lit: true,
            onPressed: () => openPhoneDownloads(context, jellyfin),
          ),
          PhoneButton(label: 'Try again', onPressed: onRetry),
        ],
      ),
    );
  }
}

/// A download's state in one mark (sized by its box): a ring filling in
/// [color] while it comes, then a filled circle with a down arrow once it's
/// on this phone.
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
