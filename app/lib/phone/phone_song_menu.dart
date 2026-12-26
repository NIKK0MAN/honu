// A song's menu on a phone (held, as the desktop's X): play it now, next or
// last (a jam guest: add it to the jam), or take it out of the queue; add it
// to a playlist (or take it out of this one), favourite it, save it to this
// phone, go to its artist or album.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/layout.dart' show phoneWindow;
import '../core/jellyfin/jellyfin_client.dart';
import '../core/playback/jams.dart';
import '../features/music/add_to_playlist.dart';
import '../features/onboarding/services.dart';
import 'phone_album.dart';
import 'phone_artist.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import 'phone_menu.dart';

Future<void> showPhoneSongMenu(
  BuildContext context,
  Jellyfin jf,
  MediaItem track, {
  required VoidCallback onPlayNow,

  /// The album page it's held on (no "Go to album" for that one).
  String? hereAlbumId,

  /// After the favourite changed.
  VoidCallback? onChanged,

  /// Its place in the queue, when held in the queue.
  int? queueIndex,

  /// A song of a playlist you may change: take it out.
  VoidCallback? onRemoveFromPlaylist,
}) {
  final music = HonuServices.maybeOf(context)?.music;
  final albumId = track.albumId;
  return showPhoneMenu(
    context,
    eyebrow: ['Song', ?track.artist].join(' · '),
    title: track.name,
    art: track.artBlurHash,
    items: [
      if (jams.joined != null && !(music?.active ?? false))
        PhoneMenuItem(HonuIcons.plus, 'Add to jam', () => jams.add([track]))
      else ...[
        PhoneMenuItem(HonuIcons.play, 'Play now', onPlayNow),
        if (music != null && queueIndex != null)
          PhoneMenuItem(
            HonuIcons.minus,
            'Remove from queue',
            () => music.removeAt(queueIndex),
          )
        else if (music != null) ...[
          PhoneMenuItem(
            HonuIcons.next,
            'Play next',
            () => music.playNext(jf, [track]),
          ),
          PhoneMenuItem(
            HonuIcons.plus,
            'Add to queue',
            () => music.addToQueue(jf, [track]),
          ),
        ],
      ],
      null,
      PhoneMenuItem(
        HonuIcons.addToPlaylist,
        'Add to playlist',
        () => showAddToPlaylist(context, jf, [track]),
      ),
      if (onRemoveFromPlaylist != null)
        PhoneMenuItem(
          HonuIcons.minus,
          'Remove from playlist',
          onRemoveFromPlaylist,
        ),
      PhoneMenuItem(
        HonuIcons.heart,
        track.isFavorite ? 'Remove from favourites' : 'Add to favourites',
        () async {
          final on = !track.isFavorite;
          try {
            await jf.setFavorite(track.id, on);
          } on JellyfinException {
            return;
          }
          track.setUserData(favorite: on);
          onChanged?.call();
        },
      ),
      if (!phoneWindow) phoneDownloadRow(jf, [track]),
      null,
      if (track.artistRef case final artist?)
        PhoneMenuItem(
          HonuIcons.artist,
          'Go to artist',
          () => openPhoneArtistOf(context, jf, track),
          value: artist.name,
        ),
      if (albumId != null && albumId != hereAlbumId)
        PhoneMenuItem(HonuIcons.album, 'Go to album', () async {
          try {
            final album = await jf.item(albumId);
            if (context.mounted) openPhoneAlbum(context, jf, album);
          } on JellyfinException {
            // Offline: stay here.
          }
        }, value: track.album),
    ],
  );
}

/// A list row's place: in from the sides, its hairline under it. Outside
/// any swipe, so the line stays put and a swipe's colour fills flush to it.
class PhoneRowLine extends StatelessWidget {
  const PhoneRowLine({
    super.key,
    this.side = 24,
    this.line = true,
    required this.child,
  });
  final double side;
  final bool line;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: side),
    child: line
        ? DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: context.colors.borderHairline),
              ),
            ),
            child: child,
          )
        : child,
  );
}

/// What swiping a song does, by name (VoiceOver's Actions): adds it to the
/// queue (a jam guest: to the jam). Empty without music.
Map<String, VoidCallback> addToQueueAction(
  BuildContext context,
  Jellyfin jf,
  MediaItem track,
) {
  final music = HonuServices.maybeOf(context)?.music;
  if (music == null) return const {};
  return jams.joined != null && !music.active
      ? {
          'Add to jam': () => jams.add([track]),
        }
      : {
          'Add to queue': () => music.addToQueue(jf, [track]),
        };
}

/// A song row swiped right adds the song to the queue (a jam guest: to the
/// jam), then springs back; its album's colour and a plus show behind it,
/// between its lines, then Honu's green and a check once far enough to add.
/// The side margin is left to the page's swipe back.
class PhoneSwipeToQueue extends StatefulWidget {
  const PhoneSwipeToQueue({
    super.key,
    required this.jf,
    required this.track,
    required this.child,
    this.color,
    this.side = 24,
    this.line = true,
  });
  final Jellyfin jf;
  final MediaItem track;

  /// The row without its own margin or line.
  final Widget child;

  /// Its album's colour; sage if null.
  final Color? color;
  final double side;
  final bool line;

  @override
  State<PhoneSwipeToQueue> createState() => _PhoneSwipeToQueueState();
}

class _PhoneSwipeToQueueState extends State<PhoneSwipeToQueue> {
  /// Far enough across that letting go adds it.
  bool _reached = false;

  /// Added: the check stays until the row is back.
  bool _added = false;

  void _moved(DismissUpdateDetails d) {
    if (d.reached && !d.previousReached) HapticFeedback.lightImpact();
    final added = _added && d.progress > 0;
    if (d.reached == _reached && added == _added) return;
    setState(() {
      _reached = d.reached;
      _added = added;
    });
  }

  @override
  Widget build(BuildContext context) {
    final PhoneSwipeToQueue(:jf, :track, :child) = widget;
    final music = HonuServices.maybeOf(context)?.music;
    final c = context.colors;
    final tint = widget.color ?? c.accentSage;
    final on = _reached || _added;
    return PhoneRowLine(
      side: widget.side,
      line: widget.line,
      child: music == null
          ? child
          : Dismissible(
              key: ValueKey(track.id),
              direction: DismissDirection.startToEnd,
              dismissThresholds: const {DismissDirection.startToEnd: 0.25},
              onUpdate: _moved,
              confirmDismiss: (_) async {
                addToQueueAction(context, jf, track).values.single();
                _added = true;
                // Long enough to see the check.
                await Future<void>.delayed(const Duration(milliseconds: 250));
                return false;
              },
              background: AnimatedContainer(
                duration: const Duration(milliseconds: 100),
                color: on ? c.accentSage : tint.withValues(alpha: 0.22),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: HonuIcon(
                      on ? HonuIcons.check : HonuIcons.plus,
                      size: 20,
                      color: on ? c.focusOn : tint,
                    ),
                  ),
                ),
              ),
              child: child,
            ),
    );
  }
}
