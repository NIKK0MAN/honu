// The jam sheet: Start a jam opens it from Playing on. Before
// starting: what guests may do, who to invite, Start. While hosting: who's
// in (pick someone to remove them), invite more, End jam.
import 'package:material_ui/material_ui.dart';

import '../../core/playback/jams.dart';
import '../../ui/controls.dart';
import '../../ui/nav.dart';
import '../../ui/sheet.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../../ui/user_face.dart';
import '../social/social.dart';

class JamSheet extends StatefulWidget {
  const JamSheet({super.key});

  @override
  State<JamSheet> createState() => _JamSheetState();
}

class _JamSheetState extends State<JamSheet> {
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
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([jams, ?Social.current]),
    builder: (context, _) {
      final c = context.colors;
      final jam = jams.hosting;
      final friends = Social.current?.online ?? const <Friend>[];
      Widget label(String text) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 4),
        child: Text(
          HonuText.label(text),
          style: HonuText.labelStyle.copyWith(color: c.textOnPlastic),
        ),
      );

      if (jam == null) {
        // Starting (before there's a jam).
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            const HonuSheetHeader(eyebrow: 'Playing on', title: 'Start a jam'),
            const SizedBox(height: 8),
            Text(
              'Plays here. Anyone nearby can join.',
              style: HonuText.bodySmall.copyWith(color: c.textSecondary),
            ),
            label('Guests'),
            HonuSettingsRow(
              label: 'Can control playback',
              autofocus: true,
              onSelect: () => setState(() => _control = !_control),
              on: _control,
              trailing: ExcludeFocus(
                child: HonuToggle(
                  value: _control,
                  semanticLabel: 'Guests can control playback',
                  onChanged: (v) => setState(() => _control = v),
                ),
              ),
            ),
            label('Invite'),
            if (friends.isEmpty)
              Text(
                'No one else is online.',
                style: HonuText.bodySmall.copyWith(color: c.textOnPlastic),
              ),
            for (final f in friends)
              HonuSheetRow(
                label: f.name,
                picture: friendFace(f.id, f.name),
                value: _picked.contains(f.id)
                    ? 'Will invite'
                    : presentStatus(f.status),
                chosen: _picked.contains(f.id),
                trailing: PickMark(_picked.contains(f.id)),
                onSelect: () => setState(
                  () => _picked.contains(f.id)
                      ? _picked.remove(f.id)
                      : _picked.add(f.id),
                ),
              ),
            const SizedBox(height: 16),
            HonuButton(
              label: _starting ? 'Starting…' : 'Start',
              stretch: true,
              onPressed: _start,
            ),
          ],
        );
      }

      // Hosting: who's in, invite more, end.
      final inJam = {for (final m in jam.members) m.id};
      final invited = {for (final m in jam.invited) m.id};
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          HonuSheetHeader(
            eyebrow: jam.guestsControl
                ? 'Guests add and control'
                : 'Guests add songs',
            title:
                'Jam · ${jam.people} '
                '${jam.people == 1 ? 'person' : 'people'}',
          ),
          label('In the jam'),
          if (jam.members.isEmpty)
            Text(
              'No one yet.',
              style: HonuText.bodySmall.copyWith(color: c.textOnPlastic),
            ),
          for (final m in jam.members)
            HonuSheetRow(
              label: m.name,
              picture: friendFace(m.id, m.name),
              value: 'Remove',
              onSelect: () => jams.remove(m.id),
            ),
          label('Invite'),
          if (friends.every((f) => inJam.contains(f.id)))
            Text(
              'No one else is online.',
              style: HonuText.bodySmall.copyWith(color: c.textOnPlastic),
            ),
          for (final f in friends)
            if (!inJam.contains(f.id))
              HonuSheetRow(
                label: f.name,
                picture: friendFace(f.id, f.name),
                value: invited.contains(f.id)
                    ? 'Invited'
                    : presentStatus(f.status),
                chosen: invited.contains(f.id),
                trailing: PickMark(invited.contains(f.id)),
                autofocus: f == friends.first,
                onSelect: () => invited.contains(f.id)
                    ? jams.remove(f.id) // take the invite back
                    : jams.invite(f.id),
              ),
          const SizedBox(height: 16),
          HonuButton(
            label: 'End jam',
            stretch: true,
            onPressed: () {
              jams.end();
              Navigator.of(context).pop();
            },
          ),
        ],
      );
    },
  );
}
