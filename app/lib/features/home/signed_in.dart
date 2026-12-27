// Someone signed in: what runs for them whichever layout shows (Honu Social,
// their other devices, jams and watch parties), and their home in it. A
// computer's window getting narrow or wide swaps the home, not these.
import 'package:material_ui/material_ui.dart';

import '../../core/downloads.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/jellyfin/live.dart';
import '../../core/playback/devices.dart';
import '../../core/playback/jams.dart';
import '../../core/playback/music.dart';
import '../../core/playback/parties.dart';
import '../../core/playback/remote.dart';
import '../../core/playback/remote_film.dart';
import '../../core/playback/remote_music.dart';
import '../../core/updates.dart' show storeBuild;
import '../../phone/phone_shell.dart';
import '../../ui/layout.dart' show canDownload, onPhone, phoneLayout;
import '../onboarding/services.dart';
import '../player/player_page.dart';
import '../social/social.dart';
import 'home_page.dart';

/// Where you are at home, kept as the layout changes: the section ("Home",
/// "Movies"…) and what's typed in Search ('': it's closed).
class HomePlace {
  String section = 'Home';
  String search = '';

  /// The film on Home's big picture, by its id.
  String? hero;

  /// The server's libraries, once known: the desktop's tabs show at once.
  List<Library>? libraries;

  /// The music, or the film, on another of your devices, as players (the
  /// phone's home makes them when first needed; its Now Playing may still
  /// show one once that home is gone).
  RemoteMusic? remoteMusic;
  RemoteFilm? remoteFilm;

  void dispose() {
    remoteMusic?.dispose();
    remoteFilm?.dispose();
  }
}

class SignedIn extends StatefulWidget {
  const SignedIn({super.key, required this.jellyfin});
  final Jellyfin jellyfin;

  @override
  State<SignedIn> createState() => _SignedInState();
}

class _SignedInState extends State<SignedIn> {
  final _place = HomePlace();

  /// Honu Social: friends' presence and your status.
  late final _social = Social(widget.jellyfin);

  /// Your other devices can hand music to this one or control it, and it
  /// sees theirs (Playing on).
  late final _live = JellyfinLive(widget.jellyfin);

  @override
  void initState() {
    super.initState();
    final jf = widget.jellyfin;
    _social.start();
    _live.start();
    devices.attach(jf);
    jf.reachable.addListener(_carryOn);
    final music = HonuServices.of(context).music;
    if (music == null) return;
    // Songs started here go to the device with the music, if another.
    music.elsewhere = devices.sendSongs;
    _live.commands
        .where((c) => remoteCommands.contains(c.type))
        .listen((c) => applyRemote(music, jf, c));
    // The App Store's: only with a Honu Social that can block and report.
    if (!storeBuild) return _together(music);
    void once() {
      if (!_social.available) return;
      _social.removeListener(once);
      _together(music);
    }

    _social.addListener(once);
  }

  void _together(MusicPlayer music) {
    final jf = widget.jellyfin;
    jams.attach(jf, music);
    // Watch parties: joining opens the player in step.
    parties
      ..attach(jf, _live.commands)
      ..openPlayer = (item, at) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerPage(jellyfin: jf, item: item, startAt: at),
        ),
      );
  }

  /// The server's back: a computer's downloads cut off carry on (a phone's
  /// page does it, once it's sure).
  void _carryOn() {
    if (!onPhone && canDownload && widget.jellyfin.reachable.value) {
      downloads.resume(widget.jellyfin);
    }
  }

  @override
  void dispose() {
    widget.jellyfin.reachable.removeListener(_carryOn);
    _social.dispose();
    _live.close();
    devices.detach();
    jams.detach();
    parties.detach();
    _place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => phoneLayout
      ? PhoneShell(jellyfin: widget.jellyfin, social: _social, place: _place)
      : HomePage(jellyfin: widget.jellyfin, social: _social, place: _place);
}
