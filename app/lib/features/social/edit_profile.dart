// Edit profile (Figma D10c, M23): your own name and picture, from
// your profile page. Desktop and TV: the glass sheet with Edit details'
// rows, field and buttons (the TV changes the name only: no files to pick
// with a remote). Phone: the hold menu's plastic tray, its rows and the
// sign-in field; the picture comes from Photos.
import 'dart:typed_data';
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
import '../../ui/user_face.dart';
import '../music/cover_crop.dart';
import '../note.dart';
import '../onboarding/services.dart';

/// Opens Edit profile for [jf]'s user; [changed] after each change.
Future<void> editProfile(
  BuildContext context,
  Jellyfin jf, {
  required VoidCallback changed,
}) {
  final edit = _Edit(jf, changed, HonuServices.maybeOf(context));
  return phoneLayout
      ? showPhoneSheet<void>(
          context,
          (_) => Padding(
            // Above the keyboard while typing the name.
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: _PhoneSheet(edit),
          ),
        )
      : showHonuSheet<void>(context, _Sheet(edit), glass: true);
}

Future<XFile?> _pickFile() => openFile(
  acceptedTypeGroups: const [
    XTypeGroup(label: 'Images', extensions: ['jpg', 'jpeg', 'png']),
  ],
);

/// What both sheets do: save the name, change or remove the picture.
class _Edit {
  _Edit(this.jf, this.changed, this.services);
  final Jellyfin jf;
  final VoidCallback changed;
  final HonuServices? services;

  /// Runs [change]; the problem to show, or null when it worked.
  Future<String?> run(Future<void> Function() change) async {
    try {
      await change();
    } on JellyfinException catch (e) {
      return e.error == JellyfinError.unauthorized
          ? 'Your server’s admin has turned this off for you.'
          : 'That didn’t work. Try again.';
    }
    // Who's watching and the status pod take the new name and picture.
    if (services case final s?) await s.store.refresh(jf);
    changed();
    return null;
  }

  Future<String?> rename(String name) => name.trim().isEmpty
      ? Future.value('Your name can’t be empty.')
      : name.trim() == jf.userName
      ? Future.value()
      : run(() => jf.rename(name.trim()));

  /// [crop] of [photo]: the square you moved and zoomed.
  Future<String?> picture(ui.Image photo, Rect crop) => run(
    () async => jf.setPicture(await profilePicture(photo, crop), png: true),
  );

  Future<String?> remove() => run(jf.removePicture);
}

/// The picture you keep: [crop] of [photo] as a square PNG, 640 across
/// (the server shows it small, round).
Future<Uint8List> profilePicture(ui.Image photo, Rect crop) =>
    renderCover(photo, crop, size: 640);

/// One change at a time; its problem shown until the next. A chosen photo
/// is moved and zoomed (as a playlist's cover) before it's used.
mixin _Busy<T extends StatefulWidget> on State<T> {
  String? _problem;
  bool _busy = false;

  /// The photo being moved and zoomed, and the square of it that shows.
  ui.Image? _photo;
  Rect _crop = Rect.zero;

  String get _cropHint => onPhone
      ? 'Drag to move · pinch to zoom'
      : 'Drag to move · scroll to zoom';

  Widget _cropView({double max = 360}) => CoverCropView(
    max: max,
    image: _photo!,
    crop: _crop,
    circle: true,
    onChanged: (crop) => setState(() => _crop = crop),
  );

  /// Opens [pick]'s photo to move and zoom.
  Future<void> _choose(Future<XFile?> Function() pick) async {
    if (_busy) return;
    final ui.Image photo;
    try {
      final file = await pick();
      if (file == null) return;
      photo = await decodeUpright(await file.readAsBytes());
    } on Object {
      if (mounted) setState(() => _problem = 'That picture didn’t open.');
      return;
    }
    if (!mounted) return photo.dispose();
    setState(() {
      _photo?.dispose();
      _photo = photo;
      _crop = centreSquare(
        Size(photo.width.toDouble(), photo.height.toDouble()),
      );
      _problem = null;
    });
  }

  /// Use this picture: saved, then back to the sheet's rows.
  Future<void> _use(_Edit edit) async {
    final photo = _photo!;
    await _do(() => edit.picture(photo, _crop));
    if (mounted && _problem == null) {
      setState(() => _photo = null);
      photo.dispose();
    }
  }

  @override
  void dispose() {
    _photo?.dispose();
    super.dispose();
  }

  Future<void> _removePicture(_Edit edit) async {
    if (await askFirst(
      context,
      eyebrow: 'Your profile',
      title: 'Remove your picture?',
      body: 'Your initial shows instead, on every device.',
      yes: 'Remove it',
    )) {
      await _do(edit.remove);
    }
  }

  /// Runs [change]; closes the sheet after it when [close] and it worked.
  Future<void> _do(
    Future<String?> Function() change, {
    bool close = false,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final problem = await change();
    if (!mounted) return;
    if (problem == null && close) return Navigator.of(context).pop();
    setState(() {
      _busy = false;
      _problem = problem;
    });
  }
}

class _Sheet extends StatefulWidget {
  const _Sheet(this.edit);
  final _Edit edit;

  @override
  State<_Sheet> createState() => _SheetState();
}

class _SheetState extends State<_Sheet> with _Busy {
  late final _name = TextEditingController(text: widget.edit.jf.userName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final jf = widget.edit.jf;
    if (_photo != null) {
      // As a playlist's cover picture (Edit details' look).
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 24,
        children: [
          const HonuSheetHeader(eyebrow: 'Your profile', title: 'Picture'),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SheetLabel(_cropHint),
              _cropView(max: double.infinity),
            ],
          ),
          RowBleed(
            child: Row(
              spacing: 16,
              children: [
                Expanded(
                  child: HonuButton(
                    label: _busy ? 'Saving…' : 'Use this picture',
                    stretch: true,
                    autofocus: true,
                    onPressed: () => _use(widget.edit),
                  ),
                ),
                Expanded(
                  child: HonuButton(
                    label: 'Cancel',
                    stretch: true,
                    onPressed: () => setState(() => _photo = null),
                  ),
                ),
              ],
            ),
          ),
          if (_problem case final p?)
            Text(p, style: HonuText.bodySmall.copyWith(color: c.error)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const HonuSheetHeader(eyebrow: 'Your profile', title: 'Edit profile'),
        const SizedBox(height: 28),
        // A file to pick needs a mouse: the TV changes the name only.
        if (desktopLayout) ...[
          const SheetLabel('Picture'),
          HonuSheetRow(
            label: 'Choose a picture…',
            autofocus: true,
            picture: UserFace(
              url: jf.userImageUrl(jf.userId!, maxWidth: 120),
              headers: jf.headers,
              name: jf.userName ?? '',
            ),
            onSelect: () => _choose(_pickFile),
          ),
          HonuSheetRow(
            label: 'Remove picture',
            icon: HonuIcons.del,
            danger: true,
            onSelect: () => _removePicture(widget.edit),
          ),
          const SizedBox(height: 28),
        ],
        const SheetLabel('Name'),
        SheetField(
          label: 'Name',
          controller: _name,
          onDone: (_) => _do(() => widget.edit.rename(_name.text), close: true),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 28),
          child: Text(
            'You sign in with this name too, on every device.',
            style: HonuText.bodySmall.copyWith(color: c.textSecondary),
          ),
        ),
        RowBleed(
          child: Row(
            spacing: 16,
            children: [
              Expanded(
                child: HonuButton(
                  label: 'Save',
                  stretch: true,
                  autofocus: !desktopLayout,
                  onPressed: () =>
                      _do(() => widget.edit.rename(_name.text), close: true),
                ),
              ),
              Expanded(
                child: HonuButton(
                  label: 'Cancel',
                  stretch: true,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
        ),
        if (_problem case final p?) ...[
          const SizedBox(height: 16),
          Text(p, style: HonuText.bodySmall.copyWith(color: c.error)),
        ],
      ],
    );
  }
}

class _PhoneSheet extends StatefulWidget {
  const _PhoneSheet(this.edit);
  final _Edit edit;

  @override
  State<_PhoneSheet> createState() => _PhoneSheetState();
}

class _PhoneSheetState extends State<_PhoneSheet> with _Busy {
  late final _name = TextEditingController(text: widget.edit.jf.userName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() => _do(() => widget.edit.rename(_name.text), close: true);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (_photo != null) {
      // As a playlist's cover picture.
      return PhoneSheet(
        eyebrow: 'Your profile',
        title: 'Picture',
        children: [
          Padding(padding: const EdgeInsets.only(top: 8), child: _cropView()),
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
          if (_problem case final p?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                p,
                style: HonuPhoneText.body.copyWith(color: c.error),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: PhoneButton(
              label: _busy ? 'Saving…' : 'Use this picture',
              lit: true,
              onPressed: () => _use(widget.edit),
            ),
          ),
          PhoneButton(
            label: 'Cancel',
            onPressed: () => setState(() => _photo = null),
          ),
        ],
      );
    }
    return PhoneSheet(
      eyebrow: 'Your profile',
      title: 'Edit profile',
      children: [
        const SizedBox(height: 16),
        PhoneField(
          controller: _name,
          semanticLabel: 'Name',
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'You sign in with this name too, on every device.',
            style: HonuPhoneText.body.copyWith(color: c.textOnPlastic),
          ),
        ),
        if (_problem case final p?)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(p, style: HonuPhoneText.body.copyWith(color: c.error)),
          ),
        const SizedBox(height: 8),
        PhoneButton(label: 'Save name', lit: true, onPressed: _save),
        const SizedBox(height: 12),
        const PhoneMenuDivider(),
        PhoneMenuRow(
          icon: HonuIcons.user,
          label: onPhone ? 'Choose from Photos' : 'Choose a picture',
          onTap: () => _choose(
            () => onPhone
                ? ImagePicker().pickImage(
                    source: ImageSource.gallery,
                    // Room to zoom in: the square saved is 640 across.
                    maxWidth: 2048,
                    maxHeight: 2048,
                  )
                : _pickFile(),
          ),
        ),
        PhoneMenuRow(
          icon: HonuIcons.del,
          label: 'Remove picture',
          danger: true,
          onTap: () => _removePicture(widget.edit),
        ),
      ],
    );
  }
}
