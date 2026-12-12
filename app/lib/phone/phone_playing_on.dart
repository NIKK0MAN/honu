// Playing on, on a phone (PRD MU-7, MU-8): in Now Playing's tray, the tray's
// colour rises over the queue with the TV's list of where the music plays
// (this phone and your other devices, a check where it is; picking one
// moves it there), then Start a jam or the jam's people, laid out as the
// desktop's jam sheet.
import 'package:material_ui/material_ui.dart';

import '../core/playback/devices.dart';
import '../core/playback/jams.dart';
import '../core/playback/music.dart';
import '../features/music/playing_on.dart';
import '../features/social/social.dart';
import '../ui/nav.dart' show HonuStatus;
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_sort_sheet.dart';
import 'phone_ui.dart';

enum PlayingOnPage { devices, jam }

/// What rises over the queue: the devices, or the jam. [music]: this
/// phone's music (not another device's). [onPage] moves between them;
/// [onClose] lowers it again.
class PhonePlayingOn extends StatelessWidget {
  const PhonePlayingOn({
    super.key,
    required this.music,
    required this.page,
    required this.onPage,
    required this.onClose,
  });
  final MusicPlayer music;
  final PlayingOnPage page;
  final ValueChanged<PlayingOnPage> onPage;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    // Devices come and go, and the music moves, while it's open.
    listenable: Listenable.merge([devices, jams, music, ?Social.current]),
    builder: (context, _) => switch (page) {
      PlayingOnPage.devices => ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        children: [
          _Header(eyebrow: 'Music', title: playingOnTitle()),
          for (final row in playingOnRows(
            context,
            music: music,
            onClose: onClose,
          ))
            PhoneSheetRow(
              label: row.label,
              value: row.value,
              chosen: row.checked,
              // Start a jam and the jam: its page, here, not the TV's sheet.
              onTap: row.more ? () => onPage(PlayingOnPage.jam) : row.onSelect,
            ),
        ],
      ),
      PlayingOnPage.jam => _Jam(onDone: onClose),
    },
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.eyebrow, required this.title});
  final String eyebrow, title;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(
            HonuText.label(eyebrow),
            style: HonuPhoneText.label.copyWith(color: c.textSecondary),
          ),
          Text(
            title,
            style: HonuPhoneText.title.copyWith(
              fontSize: 28,
              color: c.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// The jam, laid out as the desktop's jam sheet: before it starts, what
/// guests may do, who to invite, Start; hosting, who's in, invite more,
/// End jam.
class _Jam extends StatefulWidget {
  const _Jam({required this.onDone});
  final VoidCallback onDone;

  @override
  State<_Jam> createState() => _JamState();
}

class _JamState extends State<_Jam> {
  bool _control = false;
  final _picked = <String>{}; // invited once it starts
  bool _starting = false;

  Future<void> _start() async {
    if (_starting) return;
    setState(() => _starting = true);
    await jams.start(guestsControl: _control);
    for (final id in _picked) {
      await jams.invite(id);
    }
    if (mounted) setState(() => _starting = false);
  }

  String _status(Friend f) => switch (f.status) {
    HonuStatus.away => 'Away',
    HonuStatus.doNotDisturb => 'Busy',
    _ => 'Online',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final jam = jams.hosting;
    final friends = Social.current?.online ?? const <Friend>[];
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Text(
        HonuText.label(text),
        style: HonuPhoneText.label.copyWith(color: c.textSecondary),
      ),
    );
    Widget note(String text) =>
        Text(text, style: HonuPhoneText.body.copyWith(color: c.textTertiary));
    bool invited(String id) => jam?.invited.any((m) => m.id == id) ?? false;
    final children = jam == null
        ? <Widget>[
            const _Header(eyebrow: 'Playing on', title: 'Start a jam'),
            Text(
              'The music plays here. Honus nearby see the jam and can join; '
              'invite anyone else who’s online.',
              style: HonuPhoneText.body.copyWith(color: c.textSecondary),
            ),
            label('Guests'),
            // The desktop's cream settings row with its toggle.
            GestureDetector(
              onTap: () => setState(() => _control = !_control),
              child: SizedBox(
                height: phoneControlFace,
                child: PhoneFace(
                  lit: true,
                  child: Align(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 18, right: 7),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Can skip, pause and adjust volume',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: HonuPhoneText.body.copyWith(
                                color: c.focusOn,
                              ),
                            ),
                          ),
                          _Toggle(on: _control),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            label('Invite'),
            if (friends.isEmpty) note('No one else is online right now.'),
            for (final f in friends)
              PhoneSheetRow(
                label: f.name,
                chosen: _picked.contains(f.id),
                value: _picked.contains(f.id) ? 'Will invite' : _status(f),
                onTap: () => setState(
                  () => _picked.contains(f.id)
                      ? _picked.remove(f.id)
                      : _picked.add(f.id),
                ),
              ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: PhoneChip(
                label: _starting ? 'Starting…' : 'Start',
                control: true,
                onPressed: _start,
              ),
            ),
          ]
        : <Widget>[
            _Header(
              eyebrow: jam.guestsControl
                  ? 'Guests add and control'
                  : 'Guests add songs',
              title:
                  'Jam  ·  ${jam.people} '
                  '${jam.people == 1 ? 'person' : 'people'}',
            ),
            label('In the jam'),
            if (jam.members.isEmpty) note('No one yet.'),
            for (final m in jam.members)
              PhoneSheetRow(
                label: m.name,
                chosen: false,
                value: 'Remove',
                onTap: () => jams.remove(m.id),
              ),
            label('Invite'),
            if (friends.isEmpty) note('No one else is online right now.'),
            for (final f in friends)
              if (!jam.members.any((m) => m.id == f.id))
                PhoneSheetRow(
                  label: f.name,
                  chosen: invited(f.id),
                  value: invited(f.id) ? 'Invited' : _status(f),
                  onTap: () => invited(f.id)
                      ? jams.remove(f.id) // take the invite back
                      : jams.invite(f.id),
                ),
            const SizedBox(height: 24),
            Align(
              alignment: Alignment.centerLeft,
              child: PhoneChip(
                label: 'End jam',
                control: true,
                onPressed: () {
                  jams.end();
                  widget.onDone();
                },
              ),
            ),
          ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      children: children,
    );
  }
}

/// The desktop's toggle on a cream row: a dark knob in a soft track, the
/// track sage when on.
class _Toggle extends StatelessWidget {
  const _Toggle({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      toggled: on,
      label: 'Guests can skip, pause and adjust volume',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 50,
        height: 28,
        padding: const EdgeInsets.all(3),
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: on ? c.accentSage : c.focusOn.withValues(alpha: 0.22),
        ),
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(shape: BoxShape.circle, color: c.focusOn),
        ),
      ),
    );
  }
}

/// A phone sheet of plain rows ([label], what it does); a row closes it.
Future<void> showPhoneRows(
  BuildContext context, {
  required String eyebrow,
  required String title,
  required List<(String, VoidCallback)> rows,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  barrierColor: context.colors.overlayDim,
  builder: (sheet) => PhoneSheet(
    eyebrow: eyebrow,
    title: title,
    children: [
      for (final (label, onTap) in rows)
        PhoneSheetRow(
          label: label,
          chosen: false,
          onTap: () {
            Navigator.of(sheet).pop();
            onTap();
          },
        ),
    ],
  ),
);
