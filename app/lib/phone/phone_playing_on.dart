// Playing on, on a phone: in Now Playing's tray, the tray's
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
import '../ui/controls.dart' show PlasticSwitch;
import '../ui/icons.dart';
import '../ui/nav.dart' show HonuStatus;
import '../ui/sheet.dart' show SheetRadio;
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../ui/user_face.dart';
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
            // Start a jam and the jam: its page, here, not the TV's sheet;
            // a chevron, as rows that open a level do.
            if (row.more)
              PhoneMenuRow(
                label: row.label,
                value: row.value.isEmpty ? null : row.value,
                onTap: () => onPage(PlayingOnPage.jam),
                trailing: HonuIcon(
                  HonuIcons.chev,
                  size: 16,
                  color: context.colors.textOnPlastic,
                ),
              )
            else
              PhoneMenuRow(
                label: row.label,
                value: row.value.isEmpty ? null : row.value,
                chosen: row.checked,
                trailing: switch (row.checked) {
                  final on? => SheetRadio(on),
                  null => null,
                },
                onTap: row.onSelect,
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
    HonuStatus.doNotDisturb => 'Do not disturb',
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
        Text(text, style: HonuPhoneText.body.copyWith(color: c.textOnPlastic));
    bool invited(String id) => jam?.invited.any((m) => m.id == id) ?? false;
    final children = jam == null
        ? <Widget>[
            const _Header(eyebrow: 'Playing on', title: 'Start a jam'),
            Text(
              'Plays here. Anyone nearby can join.',
              style: HonuPhoneText.body.copyWith(color: c.textSecondary),
            ),
            label('Guests'),
            // A plain row with its toggle, as the tray's other rows.
            Semantics(
              container: true,
              button: true,
              toggled: _control,
              enabled: true,
              label: 'Guests can control playback',
              excludeSemantics: true,
              onTap: () => setState(() => _control = !_control),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _control = !_control),
                child: SizedBox(
                  height: phoneControl,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Can control playback',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: HonuPhoneText.body.copyWith(
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                      PlasticSwitch(
                        value: _control,
                        size: const Size(50, 28),
                        track: _control ? c.accentSage : c.surfaceGlassStrong,
                        knob: c.focusFill,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            label('Invite'),
            if (friends.isEmpty) note('No one online.'),
            for (final f in friends)
              PhoneSheetRow(
                label: f.name,
                leading: friendFace(f.id, f.name, size: 28),
                chosen: _picked.contains(f.id),
                many: true,
                value: _picked.contains(f.id) ? 'Will invite' : _status(f),
                onTap: () => setState(
                  () => _picked.contains(f.id)
                      ? _picked.remove(f.id)
                      : _picked.add(f.id),
                ),
              ),
            const SizedBox(height: 16),
            Center(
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
                  'Jam · ${jam.people} '
                  '${jam.people == 1 ? 'person' : 'people'}',
            ),
            label('In the jam'),
            if (jam.members.isEmpty) note('No one yet.'),
            for (final m in jam.members)
              PhoneMenuRow(
                label: m.name,
                leading: friendFace(m.id, m.name, size: 28),
                value: 'Remove',
                onTap: () => jams.remove(m.id),
              ),
            label('Invite'),
            if (friends.every((f) => jam.members.any((m) => m.id == f.id)))
              note('No one else is online.'),
            for (final f in friends)
              if (!jam.members.any((m) => m.id == f.id))
                PhoneSheetRow(
                  label: f.name,
                  leading: friendFace(f.id, f.name, size: 28),
                  chosen: invited(f.id),
                  many: true,
                  value: invited(f.id) ? 'Invited' : _status(f),
                  onTap: () => invited(f.id)
                      ? jams.remove(f.id) // take the invite back
                      : jams.invite(f.id),
                ),
            const SizedBox(height: 24),
            Center(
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
