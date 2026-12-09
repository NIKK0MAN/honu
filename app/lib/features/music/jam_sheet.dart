// The jam sheet (PRD MU-8): Start a jam opens it from Playing on. Before
// starting: what guests may do, who to invite, Start. While hosting: who's
// in (pick someone to remove them), invite more, End jam.
import 'package:material_ui/material_ui.dart';

import '../../core/playback/devices.dart';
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
          style: HonuText.labelStyle.copyWith(color: c.textSecondary),
        ),
      );
      final jf = devices.jellyfin;
      Widget? face(String id, String name) => jf == null
          ? null
          : UserFace(
              url: jf.userImageUrl(id, maxWidth: 120),
              headers: jf.headers,
              name: name,
            );
      String status(Friend f) => switch (f.status) {
        HonuStatus.away => 'Away',
        HonuStatus.doNotDisturb => 'Busy',
        _ => 'Online',
      };

      if (jam == null) {
        // Starting (before there's a jam).
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            const HonuSheetHeader(eyebrow: 'Playing on', title: 'Start a jam'),
            const SizedBox(height: 8),
            Text(
              'The music plays here. Honus nearby see the jam and can join; '
              'invite anyone else who’s online.',
              style: HonuText.bodySmall.copyWith(color: c.textSecondary),
            ),
            label('Guests'),
            HonuSettingsRow(
              label: 'Can skip, pause and adjust volume',
              autofocus: true,
              onSelect: () => setState(() => _control = !_control),
              trailing: ExcludeFocus(
                child: HonuToggle(
                  value: _control,
                  semanticLabel:
                      'Guests can skip, pause, reorder and adjust volume',
                  onChanged: (v) => setState(() => _control = v),
                ),
              ),
            ),
            label('Invite'),
            if (friends.isEmpty)
              Text(
                'No one else is online right now.',
                style: HonuText.bodySmall.copyWith(color: c.textTertiary),
              ),
            for (final f in friends)
              HonuSheetRow(
                label: f.name,
                picture: face(f.id, f.name),
                value: _picked.contains(f.id) ? 'Will invite' : status(f),
                onSelect: () => setState(
                  () => _picked.contains(f.id)
                      ? _picked.remove(f.id)
                      : _picked.add(f.id),
                ),
              ),
            const SizedBox(height: 16),
            HonuButton(
              label: _starting ? 'Starting…' : 'Start',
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
                'Jam  ·  ${jam.people} '
                '${jam.people == 1 ? 'person' : 'people'}',
          ),
          label('In the jam'),
          if (jam.members.isEmpty)
            Text(
              'No one yet.',
              style: HonuText.bodySmall.copyWith(color: c.textTertiary),
            ),
          for (final m in jam.members)
            HonuSheetRow(
              label: m.name,
              picture: face(m.id, m.name),
              value: 'Remove',
              onSelect: () => jams.remove(m.id),
            ),
          label('Invite'),
          for (final f in friends)
            if (!inJam.contains(f.id))
              HonuSheetRow(
                label: f.name,
                picture: face(f.id, f.name),
                value: invited.contains(f.id) ? 'Invited' : status(f),
                autofocus: f == friends.first,
                onSelect: () => invited.contains(f.id)
                    ? jams.remove(f.id) // take the invite back
                    : jams.invite(f.id),
              ),
          const SizedBox(height: 16),
          HonuButton(
            label: 'End jam',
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
