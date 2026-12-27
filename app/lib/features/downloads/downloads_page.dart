// The desktop's Downloads: what's saved on this computer, by kind, with
// what's on its way first. Opens from the nav bar, Settings and the "Can't
// reach" screen; works with no server.
import 'package:material_ui/material_ui.dart';

import '../../core/downloads.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../ui/blurhash.dart';
import '../../ui/controls.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/media.dart';
import '../../ui/pod_lane.dart';
import '../../ui/sheet.dart';
import '../../ui/theme.dart';
import '../../ui/tile_row.dart';
import '../../ui/tokens.dart';
import '../playback/open_item.dart';
import 'download_parts.dart';

class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key, required this.jellyfin});
  final Jellyfin jellyfin;

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

/// A tile: a film, a show, an album, a playlist or a book, and its downloads.
typedef _Saved = ({MediaItem item, List<Download> saved});

class _DownloadsPageState extends State<DownloadsPage> {
  Jellyfin get _jf => widget.jellyfin;
  static const _tile = 240.0;

  @override
  void initState() {
    super.initState();
    _check();
  }

  /// Asks the server for a sign of life: `reachable` follows, and what didn't
  /// finish carries on.
  void _check() => _jf.findServer().then(
    (_) => downloads.resume(_jf),
    onError: (Object _) {},
  );

  /// On their way: a show's episodes and an album's songs together.
  static List<_Saved> _coming() {
    final out = <String, _Saved>{};
    for (final d in downloads.all.reversed.where((d) => !d.done)) {
      final i = d.item;
      final id = i.seriesId ?? (i.isTrack ? i.albumId : null) ?? i.id;
      (out[id] ??= (item: i, saved: [])).saved.add(d);
    }
    return out.values.toList();
  }

  static String _comingLine(_Saved g) => g.saved.length == 1
      ? downloadState(g.saved.single)
      // What holds up all of it, else how many are left.
      : g.saved.every((d) => d.problem != null)
      ? g.saved.first.problem!
      : '${g.saved.length} to go';

  static String _line(_Saved g) {
    final n = g.saved.length, first = g.saved.first.item;
    return [
      if (first.isEpisode) '$n episode${n == 1 ? '' : 's'}',
      if (first.isTrack) '$n song${n == 1 ? '' : 's'}',
      byteSize(g.saved.fold(0, (sum, d) => sum + d.bytes)),
    ].join(' · ');
  }

  void _open(_Saved g) {
    // An album or a playlist lists its saved songs, offline too.
    if (g.item.isAlbum || g.item.isPlaylist) {
      openItem(context, _jf, g.item);
    } else {
      openSaved(context, _jf, g.saved, offline: !_jf.reachable.value);
    }
  }

  void _menu(_Saved g, {required bool coming}) {
    final items = [for (final d in g.saved) d.item];
    showHonuSheet<void>(
      context,
      ListenableBuilder(
        listenable: downloads,
        builder: (sheet, _) {
          final choice = downloadChoice(_jf, items);
          Widget row(HonuIcons icon, String label, VoidCallback act) =>
              HonuSheetRow(
                label: label,
                icon: icon,
                danger: choice.danger && icon == choice.icon,
                autofocus: icon != choice.icon,
                onSelect: () {
                  Navigator.of(sheet).pop();
                  act();
                },
              );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              HonuSheetHeader(
                eyebrow: coming ? _comingLine(g) : _line(g),
                title: _name(g, coming: coming),
              ),
              if (!isCompactSheet(sheet)) const SizedBox(height: 16),
              if (!coming)
                row(HonuIcons.info, 'Open', () => _open(g))
              else if (g.saved.any((d) => d.problem != null))
                row(HonuIcons.download, 'Try again', _check),
              row(choice.icon, choice.label, choice.act),
            ],
          );
        },
      ),
      tint: blurHashColour(g.item.artBlurHash),
    );
  }

  Widget _art(_Saved g, {required bool square, required bool coming}) {
    final c = context.colors, i = g.item;
    final image = square ? i.cover : i.poster;
    final art = image == null
        ? ColoredBox(color: c.surfaceGlass)
        : HonuImage(
            url: _jf.imageUrl(image, maxWidth: 480),
            headers: _jf.headers,
            width: 480,
            blurHash: i.blurHash(image),
          );
    if (!coming) return art;
    return Stack(
      fit: StackFit.expand,
      children: [
        art,
        ColoredBox(color: c.ground.withValues(alpha: 0.6)),
        Center(
          child: SizedBox.square(
            dimension: 64,
            child: DownloadMark(
              progress:
                  g.saved.fold(0.0, (sum, d) => sum + (d.progress ?? 0)) /
                  g.saved.length,
              color: c.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _section(
    String title,
    List<_Saved> items, {
    bool square = false,
    bool coming = false,
  }) {
    if (items.isEmpty) return const [];
    final (:count, :gap) = tilesAcross(context, 6, _tile);
    return [
      SliverPadding(
        padding: const EdgeInsets.only(top: 24, bottom: 20),
        sliver: SliverToBoxAdapter(child: RowLabel(title)),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 96),
        sliver: SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: count,
            crossAxisSpacing: gap,
            mainAxisSpacing: 32,
            mainAxisExtent: _tile * (square ? 1 : 1.5) + 80,
          ),
          itemCount: items.length,
          itemBuilder: (context, at) {
            final g = items[at];
            final art = _art(g, square: square, coming: coming);
            final line = coming ? _comingLine(g) : _line(g);
            void open() => coming ? _menu(g, coming: true) : _open(g);
            void lift(bool on) => on ? liftToLane() : null;
            return Actions(
              actions: {
                MenuIntent: CallbackAction<MenuIntent>(
                  onInvoke: (_) => _menu(g, coming: coming),
                ),
              },
              child: square
                  ? HonuAlbum(
                      width: _tile,
                      slideDisc: false,
                      title: g.item.name,
                      subtitle: line,
                      art: art,
                      onSelect: open,
                      onFocusChange: lift,
                    )
                  : HonuPoster(
                      width: _tile,
                      title: _name(g, coming: coming),
                      subtitle: line,
                      art: art,
                      onSelect: open,
                      onFocusChange: lift,
                    ),
            );
          },
        ),
      ),
    ];
  }

  /// A song is its album's, and one episode on its way says which.
  static String _name(_Saved g, {required bool coming}) {
    final i = g.item;
    return i.isTrack
        ? i.album ?? i.name
        : coming && i.isEpisode && g.saved.length == 1
        ? '${i.title} · S${i.parentIndexNumber ?? '?'} '
              'E${i.indexNumber ?? '?'}'
        : i.title;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([downloads, _jf.reachable]),
        builder: (context, _) => CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(backLeft, 60, 96, 24),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 32,
                  children: [
                    Row(
                      spacing: 16,
                      children: [
                        HonuIconButton(
                          icon: HonuIcons.back,
                          semanticLabel: 'Back',
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                        if (!_jf.reachable.value)
                          HonuChip(
                            label: 'Offline',
                            semanticLabel: 'Offline. Try again',
                            icon: HonuIcons.wifiOff,
                            selected: false,
                            onPressed: _check, // back already?
                          ),
                      ],
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      spacing: 24,
                      children: [
                        Text(
                          'Downloads',
                          style: HonuText.section.copyWith(
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          HonuText.label(
                            '${byteSize(downloads.usedBytes)} used on this '
                            '$deviceWord',
                          ),
                          style: HonuText.labelStyle.copyWith(
                            color: c.textTertiary,
                          ),
                        ),
                      ],
                    ),
                    if (downloads.all.isEmpty)
                      Text(
                        'Nothing saved yet. Movies, episodes and albums have a '
                        'download button on their page.',
                        style: HonuText.body.copyWith(color: c.textSecondary),
                      ),
                  ],
                ),
              ),
            ),
            ..._section('On the way', _coming(), coming: true),
            ..._section('Movies', downloads.shelf('movies')),
            ..._section('TV shows', downloads.shelf('tvshows')),
            ..._section('Music', downloads.shelf('music'), square: true),
            ..._section('Books', downloads.shelf('books')),
            const SliverPadding(padding: EdgeInsets.only(bottom: laneRoom)),
          ],
        ),
      ),
    );
  }
}
