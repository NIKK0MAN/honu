// The phone's signed-in shell (Figma M01): the five sections under a
// floating plastic tab bar (Glass A) at the bottom.
import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../core/jellyfin/live.dart';
import '../core/playback/devices.dart';
import '../core/playback/jams.dart';
import '../core/playback/music.dart';
import '../core/playback/parties.dart';
import '../core/playback/remote.dart';
import '../core/playback/remote_film.dart';
import '../core/playback/remote_music.dart';
import '../features/onboarding/services.dart';
import '../features/player/player_page.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../features/social/social.dart';
import 'phone_home.dart';
import 'phone_library.dart';
import 'phone_mini_player.dart';
import 'phone_party_pod.dart';
import 'phone_music.dart';
import 'phone_ui.dart';

class PhoneShell extends StatefulWidget {
  const PhoneShell({super.key, required this.jellyfin});
  final Jellyfin jellyfin;

  @override
  State<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends State<PhoneShell> {
  static const tabs = ['Home', 'Movies', 'TV', 'Music', 'Books'];
  int _tab = 0;

  /// The server's libraries; a tab shows the first of its kind.
  List<Library>? _libraries;

  /// Your other devices can hand music to this phone or control it, and
  /// it sees theirs (Playing on), as the TV's Home does.
  late final _live = JellyfinLive(widget.jellyfin);
  // Friends and your status (Home's avatars, Playing on's invites).
  late final _social = Social(widget.jellyfin);

  /// The music on another of your devices, shown and controlled when
  /// nothing plays here (made when first needed).
  RemoteMusic? _remoteMusic;

  /// A film on another of your devices (the box), its remote shown when no
  /// music plays anywhere (made when first needed).
  RemoteFilm? _remoteFilm;

  bool _started = false;

  @override
  void initState() {
    super.initState();
    widget.jellyfin.libraries().then(
      (l) => mounted ? setState(() => _libraries = l) : null,
      onError: (_) => mounted ? setState(() => _libraries = const []) : null,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Not in single-screen tests (no app around): it polls the server.
    final music = HonuServices.maybeOf(context)?.music;
    if (music == null) return;
    _live.start();
    devices.attach(widget.jellyfin);
    // Songs started here go to the device with the music, if another.
    music.elsewhere = devices.sendSongs;
    _live.commands
        .where((c) => remoteCommands.contains(c.type))
        .listen((c) => applyRemote(music, widget.jellyfin, c));
    jams.attach(widget.jellyfin, music); // MU-8
    // Watch parties (SO-13), as the TV's Home: joining opens the player
    // in step.
    parties
      ..attach(widget.jellyfin, _live.commands)
      ..openPlayer = (item, at) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              PlayerPage(jellyfin: widget.jellyfin, item: item, startAt: at),
        ),
      );
    parties.addListener(_partyChanged);
    _social.start();
  }

  /// What the player showed when last heard: closing it in a watch party
  /// comes back to Home, where the party's pod has Rejoin (Figma M20b).
  String? _wasWatching;
  void _partyChanged() {
    final now = parties.watching;
    if (_wasWatching != null &&
        now == null &&
        parties.current != null &&
        mounted) {
      final shell = ModalRoute.of(context);
      Navigator.of(context).popUntil((r) => r == shell);
      setState(() => _tab = 0);
    }
    _wasWatching = now;
  }

  @override
  void dispose() {
    _live.close();
    _social.dispose();
    devices.detach();
    jams.detach();
    parties
      ..removeListener(_partyChanged)
      ..detach();
    _remoteMusic?.dispose();
    _remoteFilm?.dispose();
    super.dispose();
  }

  /// The music the mini player shows: this phone's, or another device's
  /// when nothing plays here.
  /// A film playing on the box comes before music paused here.
  MusicPlayer _shown(MusicPlayer music) {
    final film = devices.film;
    final filmPlaying = film != null && !devices.pausedOf(film);
    if (music.playing || (music.active && !filmPlaying)) return music;
    if (!music.active && devices.elsewhere != null) {
      return _remoteMusic ??= RemoteMusic();
    }
    if (film != null) return _remoteFilm ??= RemoteFilm();
    return music;
  }

  Widget _section(String title, String type, HonuColors c) {
    final libraries = _libraries;
    if (libraries == null) return const SizedBox.expand();
    final library = libraries
        .where((l) => l.collectionType == type)
        .firstOrNull;
    if (library == null) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(
                title,
                style: HonuPhoneText.title.copyWith(color: c.textPrimary),
              ),
              Text(
                'This server has no ${title == 'TV' ? 'TV' : title.toLowerCase()} library.',
                style: HonuPhoneText.body.copyWith(color: c.textSecondary),
              ),
            ],
          ),
        ),
      );
    }
    return type == 'music'
        ? PhoneMusic(jellyfin: widget.jellyfin, library: library)
        : PhoneLibraryPage(
            jellyfin: widget.jellyfin,
            library: library,
            title: title,
          );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      body: Stack(
        children: [
          // Each section keeps its place (scroll) while another is open.
          IndexedStack(
            index: _tab,
            children: [
              PhoneHome(
                jellyfin: widget.jellyfin,
                onSection: (type) => setState(
                  () => _tab =
                      1 +
                      const [
                        'movies',
                        'tvshows',
                        'music',
                        'books',
                      ].indexOf(type),
                ),
              ),
              for (final (t, type) in [
                ('Movies', 'movies'),
                ('TV', 'tvshows'),
                ('Music', 'music'),
                ('Books', 'books'),
              ])
                _section(t, type, c),
            ],
          ),
          // Music playing: its pod just above the tab bar (Figma M06).
          if (HonuServices.maybeOf(context)?.music case final music?)
            Positioned(
              left: 24,
              right: 24,
              bottom: (bottom > 0 ? bottom : 16) + phoneControl + 8,
              // Which music shows changes as it plays, pauses or moves.
              child: ListenableBuilder(
                listenable: Listenable.merge([music, devices, parties]),
                builder: (_, _) {
                  // In a watch party with the player closed: the party
                  // holds this place (Figma M20b), Rejoin on it.
                  if ((parties.current, parties.playing)
                      case (final party?, final item?)
                      when parties.watching == null) {
                    return PhonePartyPod(party: party, item: item);
                  }
                  final shown = _shown(music);
                  // The disc on other pages' pods shows the same.
                  if (phoneMiniMusic.value != shown) {
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => phoneMiniMusic.value = shown,
                    );
                  }
                  return PhoneMiniPlayer(music: shown);
                },
              ),
            ),
          Positioned(
            left: 24,
            right: 24,
            bottom: bottom > 0 ? bottom : 16,
            child: PhoneTabBar(
              tabs: tabs,
              chosen: _tab,
              onChoose: (i) => setState(() => _tab = i),
            ),
          ),
        ],
      ),
    );
  }
}

/// The tab bar (Figma "Tab bar · Glass A"): a plastic pill [phoneControl] tall, the
/// tab you're on in a resting plastic face.
class PhoneTabBar extends StatelessWidget {
  const PhoneTabBar({
    super.key,
    required this.tabs,
    required this.chosen,
    required this.onChoose,
  });

  final List<String> tabs;
  final int chosen;
  final ValueChanged<int> onChoose;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LayoutBuilder(
      // Figma "Soft · Nav bars": a slim bar as tall as the page controls,
      // the chosen tab a raised dome inset as a back button's face is.
      builder: (context, box) => PhonePlastic(
        size: Size(box.maxWidth, phoneControl),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: (phoneControl - phoneControlFace) / 2,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final (i, t) in tabs.indexed)
                Semantics(
                  button: true,
                  selected: i == chosen,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChoose(i),
                    child: SizedBox(
                      height: phoneControl,
                      child: Center(
                        child: () {
                          final label = Container(
                            height: phoneControlFace,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              t,
                              style:
                                  (i == chosen
                                          ? HonuPhoneText.bodyMedium
                                          : HonuPhoneText.body)
                                      .copyWith(
                                        color: i == chosen
                                            ? c.textPrimary
                                            : c.textSecondary,
                                      ),
                            ),
                          );
                          return i == chosen ? PhoneFace(child: label) : label;
                        }(),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
