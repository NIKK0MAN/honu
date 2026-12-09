// The Playing on menu (PRD MU-7, MU-8; Figma 11f, 11i, 11j): which device
// the music plays on, from the mini player and Now Playing alike. One list:
// this device and your others, a check where the music is; picking one
// moves it there. With music here, Start a jam; in a jam, its people.
import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/devices.dart';
import '../../core/playback/jams.dart';
import '../../core/playback/music.dart';
import '../../ui/pod_menu.dart';
import '../../ui/sheet.dart';
import 'jam_sheet.dart';

/// The menu's title: a guest sees the jam.
String playingOnTitle() => switch (jams.joined) {
  final jam? =>
    'Jam  ·  ${jam.people} ${jam.people == 1 ? 'person' : 'people'}',
  null => 'Playing on',
};

/// The speaker button's menu (Now Playing's pod and the mini player): with
/// music playing (here or on another of your devices: [playing] controls
/// it), Shuffle, Repeat and Instant mix first, then the devices under a
/// Playing on heading; else just the devices. [music]: this device's.
List<PodMenuRow> musicMenuRows(
  BuildContext context, {
  required MusicPlayer music,
  MusicPlayer? playing,
  required VoidCallback onClose,
}) {
  final p = playing ?? music, jf = p.jellyfin;
  if (!_ownRows(p) || jf == null) {
    return playingOnRows(context, music: music, onClose: onClose);
  }
  return [
    PodMenuRow(
      label: 'Shuffle',
      value: p.shuffle ? 'On' : 'Off',
      start: true,
      onSelect: () => p.shuffle = !p.shuffle,
    ),
    PodMenuRow(
      label: 'Repeat',
      value: p.repeat.label,
      onSelect: () => p.repeat =
          MusicRepeat.values[(p.repeat.index + 1) % MusicRepeat.values.length],
    ),
    PodMenuRow(
      label: 'Instant mix',
      value: 'From this song',
      // A station of songs like the one playing (PRD MU-5), on the device
      // playing it.
      onSelect: () async {
        final track = p.current;
        onClose();
        if (track == null) return;
        try {
          final mix = await jf.instantMix(track.id);
          if (mix.isNotEmpty) await p.play(jf, mix);
        } on JellyfinException {
          // Nothing changes; the song keeps playing.
        }
      },
    ),
    ...playingOnRows(
      context,
      music: music,
      onClose: onClose,
      heading: 'Playing on',
    ),
  ];
}

/// Shuffle, Repeat and Instant mix show: music is playing (not as a jam
/// guest: the host decides).
bool _ownRows(MusicPlayer music) =>
    music.current != null && jams.joined == null;

/// The menu's title and the headings its rows take (for its height).
String musicMenuTitle(MusicPlayer playing) =>
    _ownRows(playing) && playing.jellyfin != null
    ? 'Now playing'
    : playingOnTitle();
int musicMenuHeadings(MusicPlayer playing) =>
    _ownRows(playing) && playing.jellyfin != null ? 1 : 0;

/// The rows. [onClose] closes the menu. [heading]: under that heading
/// (other rows come first, and focus starts on those).
List<PodMenuRow> playingOnRows(
  BuildContext context, {
  required MusicPlayer music,
  required VoidCallback onClose,
  String? heading,
}) {
  final first = heading == null;
  void sheet() {
    onClose();
    showHonuSheet<void>(context, const JamSheet());
  }

  // A guest: the host and the others; leave.
  if (jams.joined case final jam?) {
    final me = devices.jellyfin?.userId;
    return [
      PodMenuRow(
        label: jam.hostName,
        value: 'Host',
        start: true,
        onSelect: () {},
      ),
      for (final m in jam.members)
        if (m.id != me) PodMenuRow(label: m.name, onSelect: () {}),
      PodMenuRow(
        label: 'Leave jam',
        onSelect: () {
          onClose();
          jams.leave();
        },
      ),
    ];
  }
  final elsewhere = music.active ? null : devices.elsewhere;
  return [
    PodMenuRow(
      heading: heading,
      label: 'This device',
      checked: music.active,
      start: first && elsewhere == null,
      onSelect: () {
        onClose();
        if (elsewhere != null) devices.continueHere(elsewhere, music);
      },
    ),
    for (final d in devices.all)
      PodMenuRow(
        label: d.name,
        checked: d.sessionId == elsewhere?.sessionId,
        start: first && d.sessionId == elsewhere?.sessionId,
        value: d.sessionId == elsewhere?.sessionId
            ? (devices.pausedOf(d) ? 'Paused' : 'Playing')
            : '',
        onSelect: () {
          onClose();
          devices.moveTo(d, music);
        },
      ),
    // The music plays here: others can join in (MU-8). Hosting: who's
    // in and invites (the jam sheet), or end it.
    if (jams.hosting case final jam?) ...[
      PodMenuRow(
        label: 'Jam',
        value: '${jam.people} ${jam.people == 1 ? 'person' : 'people'}',
        more: true,
        onSelect: sheet,
      ),
      PodMenuRow(
        label: 'End jam',
        onSelect: () {
          onClose();
          jams.end();
        },
      ),
    ] else if (music.active && jams.available)
      PodMenuRow(label: 'Start a jam', more: true, onSelect: sheet),
  ];
}
