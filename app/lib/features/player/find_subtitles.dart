// Find subtitles (PRD PL-4b): the right-hand sheet that searches the
// server's subtitle providers (OpenSubtitles) for a film or episode. Pick a
// language (your Jellyfin subtitle language to start), see what's out
// there, and A downloads one to the server next to the file. The sheet
// closes with true once one is downloaded, so the caller can pick it up.
import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/log.dart';
import '../../phone/phone_sort_sheet.dart'
    show PhoneMenuRow, PhoneSheet, PhoneSheetRow;
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/sheet.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';

/// Whether this user may find subtitles (an admin allows it per user);
/// asked once per server session.
final _allowed = Expando<Future<bool>>();

Future<bool> canFindSubtitles(Jellyfin jf) =>
    _allowed[jf] ??= jf.subtitleRights().then(
      (r) {
        if (!r.allowed) log('[subtitles] finding not allowed for this user');
        return r.allowed;
      },
      onError: (Object e) {
        // A failed ask isn't a no: ask again next time.
        log('[subtitles] rights: $e');
        _allowed[jf] = null;
        return false;
      },
    );

/// Opens the sheet for [item]; true once a subtitle was downloaded.
/// [phoneSheet]: on a phone, the phone's own sheet (the player's); a
/// details page's settings keep the sheet that matches its menu.
Future<bool> findSubtitles(
  BuildContext context,
  Jellyfin jf,
  MediaItem item, {
  bool phoneSheet = true,
}) async {
  final phone = phoneLayout && phoneSheet;
  return await _sheet<bool>(
        context,
        _FindSubtitles(jellyfin: jf, item: item, phone: phone),
        phone: phone,
      ) ??
      false;
}

/// A phone's comes up from the bottom in its plastic; else the side sheet.
Future<T?> _sheet<T>(
  BuildContext context,
  Widget child, {
  required bool phone,
}) => phone
    ? showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        barrierColor: context.colors.overlayDim,
        builder: (_) => child,
      )
    : showHonuSheet<T>(context, child);

class _FindSubtitles extends StatefulWidget {
  const _FindSubtitles({
    required this.jellyfin,
    required this.item,
    required this.phone,
  });
  final Jellyfin jellyfin;
  final MediaItem item;
  final bool phone;

  @override
  State<_FindSubtitles> createState() => _FindSubtitlesState();
}

class _FindSubtitlesState extends State<_FindSubtitles> {
  Jellyfin get _jf => widget.jellyfin;

  String _code = 'eng';
  String? _name;
  List<({String name, String code})> _languages = const [];
  List<RemoteSubtitle>? _found; // null: searching
  String? _problem;
  String? _downloading; // the result being fetched

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final rights = await _jf.subtitleRights();
      _code = rights.language ?? 'eng';
      _languages = await _jf.subtitleLanguages();
    } on JellyfinException {
      // Search in English with the code's own name.
    }
    _search();
  }

  String get _languageName =>
      _name ??
      _languages.where((l) => l.code == _code).firstOrNull?.name ??
      _code.toUpperCase();

  Future<void> _search() async {
    setState(() {
      _found = null;
      _problem = null;
    });
    try {
      final found = await _jf.searchSubtitles(widget.item.id, _code);
      // Exact matches for this file first, then the most downloaded.
      found.sort((a, b) {
        if (a.perfect != b.perfect) return a.perfect ? -1 : 1;
        return (b.downloads ?? 0).compareTo(a.downloads ?? 0);
      });
      if (mounted) setState(() => _found = found);
    } on JellyfinException {
      if (mounted) {
        setState(() {
          _found = const [];
          _problem = 'The server couldn’t search right now. Try again soon.';
        });
      }
    }
  }

  Future<void> _pickLanguage() async {
    if (_languages.isEmpty) return;
    final picked = await _sheet<({String name, String code})>(
      context,
      phone: widget.phone,
      widget.phone
          ? PhoneSheet(
              eyebrow: 'Find subtitles',
              title: 'Language',
              children: [
                for (final l in _languages)
                  PhoneSheetRow(
                    label: l.name,
                    chosen: l.code == _code,
                    onTap: () => Navigator.of(context).pop(l),
                  ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                const HonuSheetHeader(
                  eyebrow: 'Find subtitles',
                  title: 'Language',
                ),
                const SizedBox(height: 16),
                for (final l in _languages)
                  HonuSheetRow(
                    label: l.name,
                    icon: l.code == _code ? HonuIcons.check : null,
                    autofocus: l.code == _code,
                    onSelect: () => Navigator.of(context).pop(l),
                  ),
              ],
            ),
    );
    if (picked == null || !mounted || picked.code == _code) return;
    setState(() {
      _code = picked.code;
      _name = picked.name;
    });
    _search();
  }

  Future<void> _download(RemoteSubtitle s) async {
    if (_downloading != null) return;
    setState(() {
      _downloading = s.id;
      _problem = null;
    });
    try {
      await _jf.downloadSubtitle(widget.item.id, s.id);
      if (mounted) Navigator.of(context).pop(true);
    } on JellyfinException {
      if (mounted) {
        setState(() {
          _downloading = null;
          _problem = 'That one wouldn’t download. Try another.';
        });
      }
    }
  }

  String _detail(RemoteSubtitle s) => [
    if (_downloading == s.id) 'Downloading…',
    if (_downloading != s.id && s.perfect) 'Exact match',
    if (s.hearingImpaired) 'SDH',
    if (s.machine) 'Machine',
    ?s.format?.toUpperCase(),
    if (s.downloads case final d? when d > 0)
      d >= 1000 ? '${(d / 1000).toStringAsFixed(d >= 10000 ? 0 : 1)}k' : '$d',
  ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final found = _found;
    if (widget.phone) {
      Widget note(String text, Color color) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(text, style: HonuPhoneText.body.copyWith(color: color)),
      );
      return PhoneSheet(
        eyebrow: widget.item.title,
        title: 'Find subtitles',
        children: [
          PhoneMenuRow(
            label: 'Language',
            value: _languageName,
            onTap: _pickLanguage,
          ),
          if (_problem case final p?) note(p, c.error),
          if (found == null)
            note('Searching…', c.textTertiary)
          else if (found.isEmpty && _problem == null)
            note('None found in $_languageName.', c.textSecondary)
          else
            for (final s in found.take(40))
              PhoneMenuRow(
                label: s.name,
                value: _detail(s),
                onTap: () => _download(s),
              ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        HonuSheetHeader(eyebrow: widget.item.title, title: 'Find subtitles'),
        const SizedBox(height: 16),
        HonuSettingsRow(
          label: 'Language',
          value: _languageName,
          autofocus: true,
          onSelect: _pickLanguage,
        ),
        const SizedBox(height: 16),
        if (_problem case final p?)
          Text(p, style: HonuText.bodySmall.copyWith(color: c.error)),
        if (found == null)
          Text(
            HonuText.label('Searching…'),
            style: HonuText.labelStyle.copyWith(color: c.textTertiary),
          )
        else if (found.isEmpty && _problem == null)
          Text(
            'None found in $_languageName.',
            style: HonuText.body.copyWith(color: c.textSecondary),
          )
        else
          for (final s in found.take(40))
            HonuSheetRow(
              label: s.name,
              value: _detail(s),
              onSelect: () => _download(s),
            ),
      ],
    );
  }
}
