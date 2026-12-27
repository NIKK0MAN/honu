// The watch party sheet (Figma 16c, 16d), from the
// player's settings, like the jam sheet. Before starting: who to invite,
// Start. Hosting: who's in (pick someone to remove them), invite more, End.
// A guest: who's in, Leave.
import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/playback/devices.dart';
import '../../core/playback/parties.dart';
import '../../ui/controls.dart';
import '../../ui/layout.dart';
import '../../ui/nav.dart';
import '../../ui/sheet.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../../ui/user_face.dart';
import '../social/social.dart';
import '../../phone/phone_sort_sheet.dart'
    show
        PhoneMenuRow,
        PhoneMenuSection,
        PhoneSheet,
        PhoneSheetRow,
        showPhoneSheet;
import '../../phone/phone_ui.dart' show PhoneButton;

/// The party sheet: up from the bottom in the phone's plastic on a phone,
/// else the TV's and desktop's sheet.
Future<void> showPartySheet(
  BuildContext context, {
  required Future<String?> Function(List<String> invites) onStart,
}) => phoneLayout
    ? showPhoneSheet<void>(context, (_) => PartySheet(onStart: onStart))
    : showHonuSheet<void>(context, PartySheet(onStart: onStart));

class PartySheet extends StatefulWidget {
  const PartySheet({super.key, required this.onStart});

  /// Starts the party with these invites; why it couldn't, or null.
  final Future<String?> Function(List<String> invites) onStart;

  @override
  State<PartySheet> createState() => _PartySheetState();
}

class _PartySheetState extends State<PartySheet> {
  final _picked = <String>{}; // invited once it starts
  bool _starting = false;
  String? _problem;

  Future<void> _start() async {
    if (_starting) return;
    setState(() {
      _starting = true;
      _problem = null;
    });
    final problem = await widget.onStart(_picked.toList());
    if (!mounted) return;
    if (problem == null) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _starting = false;
        _problem = problem;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([parties, ?Social.current]),
    builder: (context, _) {
      final c = context.colors;
      final party = parties.current;
      final friends = Social.current?.online ?? const <Friend>[];
      Widget label(String text) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 4),
        child: Text(
          HonuText.label(text),
          style: HonuText.labelStyle.copyWith(color: c.textOnPlastic),
        ),
      );
      Widget none(String text) => Text(
        text,
        style: HonuText.bodySmall.copyWith(color: c.textOnPlastic),
      );

      if (phoneLayout) return _phone(c, party, friends);

      if (party == null) {
        // Starting (Figma 16c): who to invite.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            const HonuSheetHeader(
              eyebrow: 'Settings',
              title: 'Start a watch party',
            ),
            const SizedBox(height: 8),
            Text(
              'Friends you invite join right where you are; anyone can pause '
              'or skip for everyone.',
              style: HonuText.bodySmall.copyWith(color: c.textSecondary),
            ),
            label('Invite'),
            if (friends.isEmpty) none('No one else is online.'),
            for (final (i, f) in friends.indexed)
              HonuSheetRow(
                label: f.name,
                picture: friendFace(f.id, f.name),
                value: _picked.contains(f.id)
                    ? 'Will invite'
                    : presentStatus(f.status),
                chosen: _picked.contains(f.id),
                trailing: PickMark(_picked.contains(f.id)),
                autofocus: i == 0,
                onSelect: () => setState(
                  () => _picked.contains(f.id)
                      ? _picked.remove(f.id)
                      : _picked.add(f.id),
                ),
              ),
            if (_problem case final p?)
              Text(p, style: HonuText.bodySmall.copyWith(color: c.error)),
            const SizedBox(height: 16),
            HonuButton(
              label: _starting ? 'Starting…' : 'Start',
              stretch: true,
              autofocus: friends.isEmpty,
              onPressed: _start,
            ),
          ],
        );
      }

      final hosting = party == parties.hosting;
      final inParty = {for (final m in party.members) m.id};
      final invited = {for (final m in party.invited) m.id};
      final me = devices.jellyfin?.userId;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          HonuSheetHeader(
            eyebrow: party.title,
            title:
                'Watch party · ${party.people} '
                '${party.people == 1 ? 'person' : 'people'}',
          ),
          label('Watching'),
          if (!hosting)
            HonuSheetRow(
              label: party.hostName,
              picture: friendFace(party.hostId, party.hostName),
              value: 'Host',
              autofocus: true,
              onSelect: () {},
            ),
          if (hosting && party.members.isEmpty) none('No one yet.'),
          for (final m in party.members)
            if (m.id != me)
              HonuSheetRow(
                label: m.name,
                picture: friendFace(m.id, m.name),
                value: hosting ? 'Remove' : null,
                onSelect: hosting ? () => parties.remove(m.id) : () {},
              ),
          if (hosting) ...[
            label('Invite'),
            if (friends.every((f) => inParty.contains(f.id)))
              none('No one else is online.'),
            for (final (i, f) in friends.indexed)
              if (!inParty.contains(f.id))
                HonuSheetRow(
                  label: f.name,
                  picture: friendFace(f.id, f.name),
                  value: invited.contains(f.id)
                      ? 'Invited'
                      : presentStatus(f.status),
                  chosen: invited.contains(f.id),
                  trailing: PickMark(invited.contains(f.id)),
                  autofocus: i == 0,
                  onSelect: () => invited.contains(f.id)
                      ? parties.remove(f.id) // take the invite back
                      : parties.invite(f.id),
                ),
          ],
          const SizedBox(height: 16),
          HonuButton(
            label: hosting ? 'End watch party' : 'Leave watch party',
            stretch: true,
            onPressed: () {
              hosting ? parties.end() : parties.leave();
              Navigator.of(context).pop();
            },
          ),
        ],
      );
    },
  );

  /// The same sheet in the phone's rows, as its jam sheet.
  Widget _phone(HonuColors c, Party? party, List<Friend> friends) {
    Widget note(String text) =>
        Text(text, style: HonuPhoneText.body.copyWith(color: c.textOnPlastic));
    Widget button(String text, VoidCallback onPressed, {bool lit = false}) =>
        Padding(
          padding: const EdgeInsets.only(top: 20),
          child: PhoneButton(label: text, lit: lit, onPressed: onPressed),
        );

    if (party == null) {
      return PhoneSheet(
        eyebrow: 'Settings',
        title: 'Start a watch party',
        children: [
          Text(
            'Friends you invite join right where you are; anyone can pause '
            'or skip for everyone.',
            style: HonuPhoneText.body.copyWith(color: c.textSecondary),
          ),
          PhoneMenuSection('Invite'),
          if (friends.isEmpty) note('No one else is online.'),
          for (final f in friends)
            PhoneSheetRow(
              label: f.name,
              leading: friendFace(f.id, f.name, size: 28),
              chosen: _picked.contains(f.id),
              many: true,
              value: _picked.contains(f.id)
                  ? 'Will invite'
                  : presentStatus(f.status),
              onTap: () => setState(
                () => _picked.contains(f.id)
                    ? _picked.remove(f.id)
                    : _picked.add(f.id),
              ),
            ),
          if (_problem case final p?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                p,
                style: HonuPhoneText.body.copyWith(color: c.error),
              ),
            ),
          button(_starting ? 'Starting…' : 'Start', _start, lit: true),
        ],
      );
    }

    final hosting = party == parties.hosting;
    final inParty = {for (final m in party.members) m.id};
    final invited = {for (final m in party.invited) m.id};
    final me = devices.jellyfin?.userId;
    return PhoneSheet(
      eyebrow: party.title,
      title:
          'Watch party · ${party.people} '
          '${party.people == 1 ? 'person' : 'people'}',
      children: [
        PhoneMenuSection('Watching'),
        if (!hosting)
          PhoneMenuRow(
            label: party.hostName,
            leading: friendFace(party.hostId, party.hostName, size: 28),
            value: 'Host',
            onTap: null,
          ),
        if (hosting && party.members.isEmpty) note('No one yet.'),
        for (final m in party.members)
          if (m.id != me)
            PhoneMenuRow(
              label: m.name,
              leading: friendFace(m.id, m.name, size: 28),
              value: hosting ? 'Remove' : null,
              onTap: hosting ? () => parties.remove(m.id) : null,
            ),
        if (hosting) ...[
          PhoneMenuSection('Invite'),
          if (friends.every((f) => inParty.contains(f.id)))
            note('No one else is online.'),
          for (final f in friends)
            if (!inParty.contains(f.id))
              PhoneSheetRow(
                label: f.name,
                leading: friendFace(f.id, f.name, size: 28),
                chosen: invited.contains(f.id),
                many: true,
                value: invited.contains(f.id)
                    ? 'Invited'
                    : presentStatus(f.status),
                onTap: () => invited.contains(f.id)
                    ? parties.remove(f.id) // take the invite back
                    : parties.invite(f.id),
              ),
        ],
        button(hosting ? 'End watch party' : 'Leave watch party', () {
          hosting ? parties.end() : parties.leave();
          Navigator.of(context).pop();
        }),
      ],
    );
  }
}
