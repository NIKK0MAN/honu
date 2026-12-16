// New playlist (Figma 10f/10g, M22a/M22b): its name, a cover picture and
// who can see it: only you, everyone on the server, or chosen friends, each
// able to listen or also edit. The cover goes through Honu Social (Jellyfin
// lets only admins set pictures): from a file on desktop, Photos on the
// phone; the TV skips it (no picker with a remote).
import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../phone/phone_sort_sheet.dart';
import '../../phone/phone_ui.dart';
import '../../ui/controls.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/sheet.dart';
import '../../ui/sheet_input.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../social/social.dart';

enum _Who { me, everyone, friends }

/// Opens the new playlist sheet; the new playlist's id once it's made.
Future<String?> showNewPlaylist(BuildContext context, Jellyfin jf) =>
    phoneLayout
    ? showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        barrierColor: context.colors.overlayDim,
        builder: (_) => NewPlaylistSheet(jellyfin: jf),
      )
    : showHonuSheet<String>(context, NewPlaylistSheet(jellyfin: jf));

class NewPlaylistSheet extends StatefulWidget {
  const NewPlaylistSheet({super.key, required this.jellyfin});
  final Jellyfin jellyfin;

  @override
  State<NewPlaylistSheet> createState() => _NewPlaylistSheetState();
}

class _NewPlaylistSheetState extends State<NewPlaylistSheet> {
  final _name = TextEditingController();
  XFile? _cover;
  var _who = _Who.me;

  /// Friends it's shared with: true when they may edit too.
  final _shared = <String, bool>{};
  bool _choosing = false; // the Chosen friends level
  bool _saving = false;
  String? _problem;

  /// Made already, but its cover didn't save: the button just closes.
  String? _made;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  List<Friend> get _friends => Social.current?.friends ?? const [];

  // Honu Social sets the cover, and knows your friends.
  bool get _social => Social.current?.available ?? false;
  bool get _canCover => _social && (phoneLayout || desktopLayout);

  Future<void> _pickCover() async {
    final file = phoneLayout
        ? await ImagePicker().pickImage(
            source: ImageSource.gallery,
            maxWidth: 1600,
            imageQuality: 90,
          )
        : await openFile(
            acceptedTypeGroups: const [
              XTypeGroup(label: 'Images', extensions: ['jpg', 'jpeg', 'png']),
            ],
          );
    if (file != null && mounted) setState(() => _cover = file);
  }

  /// Not shared → can listen → can edit → not shared.
  void _cycle(String id) => setState(() {
    switch (_shared[id]) {
      case null:
        _shared[id] = false;
      case false:
        _shared[id] = true;
      case true:
        _shared.remove(id);
    }
  });

  String _sharedValue(String id) => switch (_shared[id]) {
    null => 'Not shared',
    false => 'Can listen',
    true => 'Can edit',
  };

  String get _friendsValue => _shared.isEmpty
      ? 'Nobody yet'
      : '${_shared.length} friend${_shared.length == 1 ? '' : 's'}';

  Future<void> _create() async {
    final nav = Navigator.of(context);
    if (_made case final id?) return nav.pop(id);
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => _problem = 'Give it a name first.');
    if (_saving) return;
    setState(() {
      _saving = true;
      _problem = null;
    });
    final jf = widget.jellyfin;
    String? id;
    try {
      id = await jf.createPlaylist(
        name,
        public: _who == _Who.everyone,
        shared: _who == _Who.friends ? _shared : const {},
      );
      if (_cover case final cover?) {
        await jf.setPlaylistCover(
          id,
          await cover.readAsBytes(),
          png: cover.name.toLowerCase().endsWith('.png'),
        );
      }
      nav.pop(id);
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _made = id;
        _problem = id == null
            ? 'Couldn’t make the playlist. Try again.'
            : 'Made it, but the cover didn’t save. '
                  'Honu Social on the server may need updating.';
      });
    }
  }

  String get _button => _made != null
      ? 'Done'
      : _saving
      ? 'Making…'
      : 'Create playlist';

  @override
  Widget build(BuildContext context) =>
      phoneLayout ? _phone(context) : _sheet(context);

  /// TV and desktop: the frosted sheet's rows.
  Widget _sheet(BuildContext context) {
    final c = context.colors;
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: Text(
        HonuText.label(text),
        style: HonuText.labelStyle.copyWith(color: c.textSecondary),
      ),
    );
    final problem = _problem;
    if (_choosing) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          HonuSheetHeader(
            eyebrow: _name.text.trim().isEmpty ? 'New playlist' : _name.text,
            title: 'Chosen friends',
          ),
          label('Select changes what they can do'),
          for (final (i, f) in _friends.indexed)
            HonuSheetRow(
              label: f.name,
              icon: HonuIcons.user,
              value: _sharedValue(f.id),
              autofocus: i == 0,
              onSelect: () => _cycle(f.id),
            ),
          const SizedBox(height: 16),
          HonuButton(
            label: 'Done',
            icon: HonuIcons.check,
            onPressed: () => setState(() => _choosing = false),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        const HonuSheetHeader(eyebrow: 'Playlists', title: 'New playlist'),
        SheetField(label: 'Name', controller: _name, max: 100),
        if (_canCover)
          HonuSheetRow(
            label: _cover == null ? 'Cover picture' : _cover!.name,
            icon: _cover == null ? HonuIcons.plus : HonuIcons.check,
            value: _cover == null ? 'Optional' : 'Change',
            onSelect: _pickCover,
          ),
        label('Who can see it'),
        ..._whoRows(
          (who, text, icon, value) => HonuSheetRow(
            label: text,
            icon: icon,
            value: value,
            onSelect: () => _choose(who),
          ),
        ),
        if (problem != null)
          Text(problem, style: HonuText.bodySmall.copyWith(color: c.error)),
        const SizedBox(height: 16),
        HonuButton(label: _button, icon: HonuIcons.plus, onPressed: _create),
      ],
    );
  }

  void _choose(_Who who) => setState(() {
    _who = who;
    if (who == _Who.friends) _choosing = true;
  });

  /// Only me, Everyone on the server, Chosen friends (with Honu Social).
  List<Widget> _whoRows(
    Widget Function(_Who, String, HonuIcons, String?) row,
  ) => [
    row(_Who.me, 'Only me', HonuIcons.lock, _who == _Who.me ? 'Chosen' : null),
    row(
      _Who.everyone,
      'Everyone on the server',
      HonuIcons.server,
      _who == _Who.everyone ? 'Chosen' : null,
    ),
    if (_social && _friends.isNotEmpty)
      row(
        _Who.friends,
        'Chosen friends',
        HonuIcons.users,
        _who == _Who.friends ? _friendsValue : null,
      ),
  ];

  /// The phone: the plastic sheet (Figma M22), above the keyboard.
  Widget _phone(BuildContext context) {
    final c = context.colors;
    final problem = _problem;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: PhoneSheet(
        eyebrow: _choosing
            ? (_name.text.trim().isEmpty ? 'New playlist' : _name.text)
            : 'Playlists',
        title: _choosing ? 'Chosen friends' : 'New playlist',
        children: _choosing
            ? [
                const PhoneMenuSection(
                  'Tap a friend to change what they can do',
                ),
                for (final f in _friends)
                  PhoneMenuRow(
                    icon: HonuIcons.user,
                    label: f.name,
                    value: _sharedValue(f.id),
                    onTap: () => _cycle(f.id),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                  child: PhoneButton(
                    label: 'Done',
                    lit: true,
                    onPressed: () => setState(() => _choosing = false),
                  ),
                ),
              ]
            : [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
                  child: PhoneField(
                    controller: _name,
                    semanticLabel: 'Name',
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                  ),
                ),
                if (_canCover)
                  PhoneMenuRow(
                    icon: _cover == null ? HonuIcons.plus : HonuIcons.check,
                    label: _cover == null ? 'Cover picture' : 'Cover chosen',
                    value: _cover == null ? 'Choose from Photos' : 'Change',
                    onTap: _pickCover,
                  ),
                const PhoneMenuDivider(),
                const PhoneMenuSection('Who can see it'),
                ..._whoRows(
                  (who, text, icon, value) => PhoneMenuRow(
                    icon: icon,
                    label: text,
                    value: value,
                    onTap: () => _choose(who),
                  ),
                ),
                if (problem != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                    child: Text(
                      problem,
                      style: HonuText.bodySmall.copyWith(color: c.error),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                  child: PhoneButton(
                    label: _button,
                    lit: true,
                    onPressed: _create,
                  ),
                ),
              ],
      ),
    );
  }
}
