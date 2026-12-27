// New playlist (Figma 10f/10g, M22a/M22b): its name, a cover picture and
// who can see it: only you, everyone on the server, or chosen friends, each
// able to listen or also edit. The cover goes through Honu Social (Jellyfin
// lets only admins set pictures): from a file on desktop, Photos on the
// phone; the TV skips it (no picker with a remote). The same sheet edits a
// playlist you may change (Figma 10h, M22c): filled in, Save changes.
import 'dart:ui' as ui;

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
import 'cover_crop.dart';

enum _Who { me, everyone, friends }

/// Opens the new playlist sheet (Edit playlist for [playlist]); the
/// playlist's id once it's made or saved.
Future<String?> showNewPlaylist(
  BuildContext context,
  Jellyfin jf, {
  MediaItem? playlist,
}) {
  final sheet = NewPlaylistSheet(jellyfin: jf, playlist: playlist);
  // From a page's Settings panel (PanelHost): a panel too, in its style.
  return phoneLayout && PanelHost.of(context) == null
      ? showPhoneSheet<String>(context, (_) => sheet)
      : showHonuSheet<String>(context, sheet);
}

class NewPlaylistSheet extends StatefulWidget {
  const NewPlaylistSheet({super.key, required this.jellyfin, this.playlist});
  final Jellyfin jellyfin;

  /// The playlist to edit; null makes a new one.
  final MediaItem? playlist;

  @override
  State<NewPlaylistSheet> createState() => _NewPlaylistSheetState();
}

class _NewPlaylistSheetState extends State<NewPlaylistSheet> {
  late final _name = TextEditingController(text: widget.playlist?.name);

  /// The picked photo, upright, and the square of it to use (Figma M22g).
  ui.Image? _cover;
  Rect _crop = Rect.zero;
  bool _cropping = false; // the Move and zoom level
  var _who = _Who.me;

  /// Friends it's shared with: true when they may edit too.
  final _shared = <String, bool>{};
  bool _choosing = false; // the Chosen friends level
  bool _saving = false;
  String? _problem;

  /// Made already, but its cover didn't save: the button just closes.
  String? _made;

  bool get _editing => widget.playlist != null;
  String get _title => _editing ? 'Edit playlist' : 'New playlist';

  @override
  void initState() {
    super.initState();
    // Editing: who sees it now.
    if (widget.playlist case final p?) {
      widget.jellyfin.playlistAccess(p.id).then((a) {
        if (!mounted) return;
        setState(() {
          _shared.addAll(a.shared);
          _who = a.public
              ? _Who.everyone
              : a.shared.isEmpty
              ? _Who.me
              : _Who.friends;
        });
      }, onError: (_) {});
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _cover?.dispose();
    super.dispose();
  }

  List<Friend> get _friends => Social.current?.friends ?? const [];

  // Honu Social sets the cover, and knows your friends.
  bool get _social => Social.current?.available ?? false;
  bool get _canCover => _social && (phoneLayout || desktopLayout);

  Future<void> _pickCover() async {
    final file = onPhone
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
    if (file == null) return;
    final ui.Image image;
    try {
      image = await decodeUpright(await file.readAsBytes());
    } on Object {
      if (mounted) setState(() => _problem = 'That picture didn’t open.');
      return;
    }
    if (!mounted) return image.dispose();
    setState(() {
      _cover?.dispose();
      _cover = image;
      _crop = centreSquare(
        Size(image.width.toDouble(), image.height.toDouble()),
      );
      _cropping = true;
      _problem = null;
    });
  }

  /// The square to move and zoom, then Use this picture.
  Widget _cropView({double max = 360}) => CoverCropView(
    max: max,
    image: _cover!,
    crop: _crop,
    onChanged: (crop) => setState(() => _crop = crop),
  );

  String get _cropHint => onPhone
      ? 'Drag to move · pinch to zoom'
      : 'Drag to move · scroll to zoom';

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
    final public = _who == _Who.everyone;
    final shared = _who == _Who.friends ? _shared : const <String, bool>{};
    String? id;
    try {
      if (widget.playlist case final p?) {
        await jf.updatePlaylist(
          p.id,
          name: name,
          public: public,
          shared: shared,
        );
        id = p.id;
      } else {
        id = await jf.createPlaylist(name, public: public, shared: shared);
      }
      if (_cover case final cover?) {
        await jf.setPlaylistCover(
          id,
          await renderCover(cover, _crop),
          png: true,
        );
      }
      nav.pop(id);
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _made = id;
        _problem = id == null
            ? _editing
                  ? 'Couldn’t save the playlist. Try again.'
                  : 'Couldn’t make the playlist. Try again.'
            : '${_editing ? 'Saved' : 'Made'} it, but the cover didn’t save. '
                  'Honu Social on the server may need updating.';
      });
    }
  }

  String get _button => _made != null
      ? 'Done'
      : _saving
      ? (_editing ? 'Saving…' : 'Making…')
      : _editing
      ? 'Save changes'
      : 'Create playlist';

  @override
  Widget build(BuildContext context) =>
      phoneLayout && sheetSurface(context) != SheetSurface.panel
      ? _phone(context)
      : _sheet(context);

  /// TV and desktop: the frosted sheet's rows.
  Widget _sheet(BuildContext context) {
    final c = context.colors;
    // As Edit details: 24 between groups, a small label above each, and
    // everything on the content column's left edge (Figma D13).
    Widget group(String label, List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [SheetLabel(label), ...children],
    );
    final problem = _problem;
    if (_cropping && _cover != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 24,
        children: [
          HonuSheetHeader(
            eyebrow: _name.text.trim().isEmpty ? _title : _name.text,
            title: 'Cover picture',
          ),
          group(_cropHint, [_cropView(max: double.infinity)]),
          HonuButton(
            label: 'Use this picture',
            icon: HonuIcons.check,
            stretch: true,
            autofocus: true,
            onPressed: () => setState(() => _cropping = false),
          ),
          HonuButton(label: 'Cancel', stretch: true, onPressed: _dropCover),
        ],
      );
    }
    if (_choosing) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 24,
        children: [
          HonuSheetHeader(
            eyebrow: _name.text.trim().isEmpty ? _title : _name.text,
            title: 'Chosen friends',
          ),
          group('Select changes what they can do', [
            for (final (i, f) in _friends.indexed)
              HonuSheetRow(
                label: f.name,
                icon: HonuIcons.user,
                value: _sharedValue(f.id),
                autofocus: i == 0,
                onSelect: () => _cycle(f.id),
              ),
          ]),
          HonuButton(
            label: 'Done',
            icon: HonuIcons.check,
            stretch: true,
            onPressed: () => setState(() => _choosing = false),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 24,
      children: [
        HonuSheetHeader(
          // Back to the playlist, as Edit details names its album.
          eyebrow: widget.playlist?.name ?? 'Playlists',
          title: _title,
        ),
        group('Name', [SheetField(label: 'Name', controller: _name, max: 100)]),
        if (_canCover)
          group('Cover picture', [
            HonuSheetRow(
              label: _cover == null ? 'Cover picture' : 'Cover chosen',
              icon: _cover == null ? HonuIcons.plus : HonuIcons.check,
              value: _cover == null && !_editing ? 'Optional' : 'Change',
              onSelect: _pickCover,
            ),
          ]),
        group('Who can see it', [
          ..._whoRows(
            (who, text, icon, value) => HonuSheetRow(
              label: text,
              icon: icon,
              value: value,
              chosen: _who == who,
              trailing: SheetRadio(_who == who),
              onSelect: () => _choose(who),
            ),
          ),
        ]),
        if (problem != null)
          Text(problem, style: HonuText.bodySmall.copyWith(color: c.error)),
        HonuButton(
          label: _button,
          icon: _editing ? HonuIcons.check : HonuIcons.plus,
          stretch: true,
          onPressed: _create,
        ),
      ],
    );
  }

  /// Not this picture after all.
  void _dropCover() => setState(() {
    _cropping = false;
    _cover?.dispose();
    _cover = null;
  });

  void _choose(_Who who) => setState(() {
    _who = who;
    if (who == _Who.friends) _choosing = true;
  });

  /// Only me, Everyone on the server, Chosen friends (with Honu Social).
  List<Widget> _whoRows(
    Widget Function(_Who, String, HonuIcons, String?) row,
  ) => [
    row(_Who.me, 'Only me', HonuIcons.lock, null),
    row(_Who.everyone, 'Everyone on the server', HonuIcons.server, null),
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
        eyebrow: _choosing || _cropping
            ? (_name.text.trim().isEmpty ? _title : _name.text)
            : 'Playlists',
        title: _cropping
            ? 'Cover picture'
            : _choosing
            ? 'Chosen friends'
            : _title,
        children: _cropping && _cover != null
            ? [
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _cropView(),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Center(
                    child: Text(
                      _cropHint,
                      style: HonuPhoneText.body.copyWith(
                        fontSize: 13,
                        color: c.textSecondary,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 8),
                  child: PhoneButton(
                    label: 'Use this picture',
                    lit: true,
                    onPressed: () => setState(() => _cropping = false),
                  ),
                ),
                PhoneButton(label: 'Cancel', onPressed: _dropCover),
              ]
            : _choosing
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
                  padding: const EdgeInsets.only(top: 16, bottom: 8),
                  child: PhoneButton(
                    label: 'Done',
                    lit: true,
                    onPressed: () => setState(() => _choosing = false),
                  ),
                ),
              ]
            : [
                Padding(
                  // As wide as the rows and dividers.
                  padding: const EdgeInsets.only(top: 8, bottom: 4),
                  child: PhoneField(
                    controller: _name,
                    semanticLabel: 'Name',
                    autofocus: !_editing,
                    textInputAction: TextInputAction.done,
                  ),
                ),
                if (_canCover)
                  PhoneMenuRow(
                    icon: _cover == null ? HonuIcons.plus : HonuIcons.check,
                    label: _cover == null ? 'Cover picture' : 'Cover chosen',
                    value: _cover == null && !_editing
                        ? 'Choose from Photos'
                        : 'Change',
                    onTap: _pickCover,
                  ),
                const PhoneMenuDivider(),
                const PhoneMenuSection('Who can see it'),
                ..._whoRows(
                  (who, text, icon, value) => PhoneMenuRow(
                    icon: icon,
                    label: text,
                    value: value,
                    chosen: _who == who,
                    trailing: SheetRadio(_who == who),
                    onTap: () => _choose(who),
                  ),
                ),
                if (problem != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      problem,
                      style: HonuPhoneText.body.copyWith(color: c.error),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 8),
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
