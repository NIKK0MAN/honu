// Figma M14 · Downloads: what's saved here, grouped (a series'
// episodes, an album's songs), with what's still on its way. Opens from
// Home; works with no server (the art falls back to its colours).

import 'package:material_ui/material_ui.dart';

import '../features/downloads/download_parts.dart';
import '../core/downloads.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../ui/icons.dart';
import '../ui/layout.dart' show deviceWord;
import '../ui/plastic.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_menu.dart';
import 'phone_details.dart';
import 'phone_mini_player.dart';
import 'phone_ui.dart';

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

  @override
  void initState() {
    super.initState();
    _check();
  }

  /// Asks the server for a sign of life: `reachable` follows.
  void _check() => _jf.publicInfo().then(
    (_) => downloads.resume(_jf),
    onError: (Object _) {},
  );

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
                        'S${first.parentIndexNumber ?? '?'} E${first.indexNumber ?? '?'}'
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
              : (title: first.name, line: 'Movie · $size', items: items);
        }(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: Stack(
        children: [
          _list(c, top),
          // The music pod, where the shell has it (Figma M06), so saved
          // songs play and are controlled from here (offline above all).
          Positioned(
            left: phonePodSide(context),
            right: phonePodSide(context),
            bottom: phoneFloor(context), // no tab bar here
            child: ValueListenableBuilder(
              valueListenable: phoneMiniMusic,
              builder: (_, music, _) => music == null
                  ? const SizedBox()
                  : PhoneMiniPlayer(music: music),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(HonuColors c, double top) => ListenableBuilder(
    listenable: Listenable.merge([downloads, _jf.reachable]),
    builder: (context, _) {
      final offline = !_jf.reachable.value;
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
        padding: EdgeInsets.fromLTRB(
          0,
          top + 8,
          0,
          // shortcut: read once per rebuild, not on its own; fine while music
          // starts from this page (which rebuilds it).
          phoneBottomRoom(context, pod: phoneMiniMusic.value != null),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: Row(
              spacing: 12,
              children: [
                const PhoneBack(),
                if (offline)
                  PhoneChip(
                    control: true,
                    label: 'Offline',
                    icon: HonuIcons.wifiOff,
                    onPressed: _check, // back already?
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              'Downloads',
              style: HonuPhoneText.title.copyWith(color: c.textPrimary),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 0),
            child: Text(
              HonuText.label('${byteSize(used)} used on this $deviceWord'),
              style: HonuPhoneText.meta.copyWith(color: c.textSecondary),
            ),
          ),
          const SizedBox(height: 20),
          PhoneTabsPill(
            fill: true,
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
                'Nothing saved yet. Movies, episodes and albums have a '
                'download button on their page.',
                style: HonuPhoneText.body.copyWith(color: c.textSecondary),
              ),
            ),
          for (final g in groups)
            _Row(
              jellyfin: _jf,
              title: g.title,
              line: g.line,
              items: g.items,
              onTap: () => openSaved(context, _jf, g.items, offline: offline),
              onRetry: _check,
            ),
        ],
      );
    },
  );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.jellyfin,
    required this.title,
    required this.line,
    required this.items,
    required this.onTap,
    required this.onRetry,
  });
  final Jellyfin jellyfin;
  final String title, line;
  final List<Download> items;
  final VoidCallback onTap, onRetry;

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
    final state = arriving ? downloadState(d) : line;
    // Its menu, as everywhere (Figma M02c).
    void menu() => showPhoneMenu(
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
        if (arriving && d.problem != null)
          PhoneMenuItem(HonuIcons.download, 'Try again', onRetry),
        null,
        phoneDownloadRow(jellyfin, [for (final x in items) x.item]),
      ],
    );
    return PhoneTap(
      look: PhoneLook.art,
      label: '$title, ${state.replaceAll(' · ', ', ')}',
      // Nothing to play yet: its menu, to try again or stop it.
      onTap: arriving ? menu : onTap,
      onHold: menu,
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
                    HonuText.label(state),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HonuPhoneText.meta.copyWith(
                      color: d.problem != null && arriving
                          ? c.error
                          : arriving
                          ? c.accentSage
                          : c.textTertiary,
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

/// No server and nothing kept from before (Figma M24d): said the same on
/// every page that needs one, with the way to what's saved here. Honu
/// checks by itself, so no try again (but see [onRetry]).
class PhoneOffline extends StatelessWidget {
  const PhoneOffline({
    super.key,
    required this.jellyfin,
    this.text,
    this.onRetry,
  });
  final Jellyfin jellyfin;

  /// Why the page is empty (null: nothing here is downloaded).
  final String? text;

  /// The server's there but this didn't load: says that instead, and
  /// offers to try again.
  final VoidCallback? onRetry;

  /// A failure that means the server can't be reached (not a bad answer).
  static bool means(Object e) =>
      e is JellyfinException && e.error == JellyfinError.unreachable;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      child: Column(
        // The icon and words centred over the button.
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: 8,
        children: [
          HonuIcon(
            onRetry == null ? HonuIcons.wifiOff : HonuIcons.alert,
            size: 28,
            color: c.textSecondary,
          ),
          const SizedBox(height: 4),
          Text(
            onRetry == null ? 'You’re offline' : 'Couldn’t load this',
            textAlign: TextAlign.center,
            style: HonuPhoneText.button.copyWith(color: c.textPrimary),
          ),
          Text(
            text ??
                'Nothing from here is on this $deviceWord yet. What you '
                    'download plays and opens offline.',
            textAlign: TextAlign.center,
            style: HonuPhoneText.body.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: 12),
          if (onRetry case final again?)
            PhoneButton(label: 'Try again', lit: true, onPressed: again),
          PhoneButton(
            label: 'Downloads',
            lit: onRetry == null,
            onPressed: () => openDownloads(context, jellyfin),
          ),
        ],
      ),
    );
  }
}

/// Offline, on a page showing what it last had (Figma M24a): says only
/// downloads open; a tap opens Downloads. Nothing while online.
class PhoneOfflineChip extends StatelessWidget {
  const PhoneOfflineChip({super.key, required this.jellyfin});
  final Jellyfin jellyfin;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: jellyfin.reachable,
    builder: (context, online, _) => online
        ? const SizedBox.shrink()
        : PhoneChip(
            control: true,
            label: 'Offline',
            icon: HonuIcons.wifiOff,
            onPressed: () => openDownloads(context, jellyfin),
          ),
  );
}

/// [child] (an item's tile or row) as usual, or offline, when [item] isn't
/// on this phone, dimmed: a tap says why instead of opening it (Figma
/// M24a, M24b).
class OfflineDim extends StatelessWidget {
  const OfflineDim({
    super.key,
    required this.jellyfin,
    required this.item,
    required this.child,
  });
  final Jellyfin jellyfin;
  final MediaItem item;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: jellyfin.reachable,
    builder: (context, online, _) => online || downloads.has(item)
        ? child
        : MergeSemantics(
            child: Semantics(
              label: 'Not downloaded',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => showNotDownloaded(context),
                onLongPress: () => showNotDownloaded(context),
                child: IgnorePointer(
                  child: Opacity(opacity: 0.35, child: child),
                ),
              ),
            ),
          ),
  );
}

/// "Not downloaded. Connect to open it.", over the mini player for 2 s.
void showNotDownloaded(BuildContext context) {
  final overlay = Overlay.of(context);
  if (_note?.mounted ?? false) return; // one at a time
  final entry = _note = OverlayEntry(
    builder: (context) {
      final c = context.colors;
      return Positioned(
        left: 24,
        right: 24,
        // Above the mini player and the tab bar.
        bottom:
            phoneFloor(context) + phonePodPill(phonePodWidth(context)) * 2 + 20,
        child: IgnorePointer(
          child: Center(
            child: PlasticPill.soft(
              base: c.surfaceFloat,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 18, 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 10,
                  children: [
                    HonuIcon(
                      HonuIcons.download,
                      size: 18,
                      color: c.textSecondary,
                    ),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        'Not downloaded. Connect to open it.',
                        // Over the pages, with no page's text style under it.
                        style: HonuPhoneText.body.copyWith(
                          color: c.textPrimary,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
  overlay.insert(entry);
  Future<void>.delayed(const Duration(seconds: 2), () {
    if (entry.mounted) entry.remove();
  });
}

OverlayEntry? _note;
