// Commands from your other devices, applied to the music here:
// play these songs (now, next or last), pause, carry on, skip, seek, stop.
// A film playing here takes the pause, seek, stop and subtitle commands
// instead (a phone as its remote, Figma M09); songs to play now close it.
import '../jellyfin/jellyfin_client.dart';
import '../jellyfin/live.dart';
import '../log.dart';
import 'devices.dart';
import 'music.dart';
import 'volume.dart';

/// The live messages [applyRemote] is for (watch parties' SyncPlay ones,
/// which also carry a Command, are not).
const remoteCommands = {'Play', 'Playstate', 'GeneralCommand'};

/// The film player while it's open: it takes the commands that aren't
/// "play these songs".
void Function(RemoteCommand command)? filmCommands;

/// Songs sent here, one lot after the other: a long queue comes in pieces
/// (see [Jellyfin.playOnDevice]).
Future<void> _songs = Future.value();

Future<void> applyRemote(
  MusicPlayer music,
  Jellyfin jf,
  RemoteCommand command,
) async {
  final d = command.data;
  if (filmCommands case final film? when command.type != 'Play') {
    return film(command);
  }
  if (command.type == 'Play') {
    return _songs = _songs
        .then((_) => _play(music, jf, d))
        .catchError((Object e) => log('[remote] play: $e'));
  }
  if (!music.active) return;
  // Shuffle, repeat and volume, from your other device's Now Playing.
  if (command.type == 'GeneralCommand') {
    final args = switch (d['Arguments']) {
      final Map m => m,
      _ => const {},
    };
    switch (d['Name']) {
      case 'SetRepeatMode':
        music.repeat = switch (args['RepeatMode']) {
          'RepeatAll' => MusicRepeat.all,
          'RepeatOne' => MusicRepeat.one,
          _ => MusicRepeat.off,
        };
      case 'SetShuffleQueue':
        music.shuffle = args['ShuffleMode'] == 'Shuffle';
      case 'SetVolume':
        if (num.tryParse('${args['Volume']}') case final v? when v.isFinite) {
          appVolume.value = (v / 100).clamp(0.0, 1.0);
        }
    }
    return;
  }
  switch (d['Command']) {
    case 'Pause':
      music.pause();
    case 'Unpause':
      music.resume();
    case 'PlayPause':
      music.toggle();
    case 'NextTrack':
      music.next();
    case 'PreviousTrack':
      music.previous();
    case 'Seek':
      music.seekTo(fromTicks(d['SeekPositionTicks']));
    case 'Stop':
      // It may have gone to the device that stopped it (Continue here starts
      // there first): find it before clearing here, so Now Playing passes
      // straight to it rather than showing nothing.
      await devices.lookNow();
      await music.stop();
      devices.lookSoon();
  }
}

Future<void> _play(MusicPlayer music, Jellyfin jf, Map d) async {
  final ids = (d['ItemIds'] as List? ?? const []).cast<String>();
  final songs = (await jf.itemsById(ids)).where((i) => i.isTrack).toList();
  if (songs.isEmpty) return;
  switch (d['PlayCommand']) {
    // Sent to this device: they play here (nothing playing: they start).
    case 'PlayNext' when music.active:
      music.playNext(jf, songs);
    case 'PlayLast' when music.active:
      music.addToQueue(jf, songs);
    case 'PlayNext' || 'PlayLast':
      // Under a film: ready for after it, not over it.
      final film = filmCommands != null;
      await music.play(jf, songs, here: true, wait: false, paused: film);
    default: // PlayNow: from the song and moment the other device was at
      filmCommands?.call((type: 'Playstate', data: {'Command': 'Stop'}));
      await music.play(
        jf,
        songs,
        start: ((d['StartIndex'] as num?) ?? 0).toInt(),
        here: true,
      );
      final at = fromTicks(d['StartPositionTicks']);
      if (at > Duration.zero) music.seekTo(at);
  }
}
