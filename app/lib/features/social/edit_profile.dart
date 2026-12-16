// Edit profile (SO-8; Figma D10c, M23): your own name and picture, from
// your profile page. Desktop and TV: the glass sheet with Edit details'
// rows, field and buttons (the TV changes the name only: no files to pick
// with a remote). Phone: the hold menu's plastic tray, its rows and the
// sign-in field; the picture comes from Photos.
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
import '../onboarding/services.dart';

/// Opens Edit profile for [jf]'s user; [changed] after each change.
Future<void> editProfile(
  BuildContext context,
  Jellyfin jf, {
  required VoidCallback changed,
}) {
  final edit = _Edit(jf, changed, HonuServices.maybeOf(context));
  return phoneLayout
      ? showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          barrierColor: context.colors.overlayDim,
          builder: (_) => Padding(
            // Above the keyboard while typing the name.
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: _PhoneSheet(edit),
          ),
        )
      : showHonuSheet<void>(context, _Sheet(edit), glass: true);
}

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

  Future<String?> picture(XFile? file) async => file == null
      ? null
      : run(
          () async => jf.setPicture(
            await file.readAsBytes(),
            png: file.name.toLowerCase().endsWith('.png'),
          ),
        );

  Future<String?> remove() => run(jf.removePicture);
}

/// One change at a time; its problem shown until the next.
mixin _Busy<T extends StatefulWidget> on State<T> {
  String? _problem;
  bool _busy = false;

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
            onSelect: () => _do(
              () async => widget.edit.picture(
                await openFile(
                  acceptedTypeGroups: const [
                    XTypeGroup(
                      label: 'Images',
                      extensions: ['jpg', 'jpeg', 'png'],
                    ),
                  ],
                ),
              ),
            ),
          ),
          HonuSheetRow(
            label: 'Remove picture',
            icon: HonuIcons.del,
            onSelect: () => _do(widget.edit.remove),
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
        Row(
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
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Text(
            'You sign in with this name too, on every device.',
            style: HonuPhoneText.label.copyWith(color: c.textTertiary),
          ),
        ),
        if (_problem case final p?)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(p, style: HonuPhoneText.label.copyWith(color: c.error)),
          ),
        PhoneMenuRow(icon: HonuIcons.check, label: 'Save name', onTap: _save),
        const PhoneMenuDivider(),
        PhoneMenuRow(
          icon: HonuIcons.user,
          label: 'Choose from Photos',
          onTap: () => _do(
            () async => widget.edit.picture(
              await ImagePicker().pickImage(
                source: ImageSource.gallery,
                // Jellyfin shows it small: no need to send the whole photo.
                maxWidth: 1024,
                maxHeight: 1024,
                imageQuality: 90,
              ),
            ),
          ),
        ),
        PhoneMenuRow(
          icon: HonuIcons.del,
          label: 'Remove picture',
          danger: true,
          onTap: () => _do(widget.edit.remove),
        ),
      ],
    );
  }
}
