// Library tools (Figma D12–D15): for admins on desktop, the pod's settings
// have a Library group to edit an item's details, pick its pictures from
// the metadata sources, re-match it (Identify) and refresh it. Jellyfin
// only lets admins change these, so the group shows for admins alone.
import 'dart:ui' show TargetImageSize;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../note.dart';
import '../../ui/controls.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/blurhash.dart';
import '../../ui/pod.dart';
import '../../ui/layout.dart';
import '../../ui/pod_menu.dart';
import '../../ui/plastic.dart';
import '../../ui/sheet.dart';
import '../../ui/sheet_input.dart';
import '../../ui/theme.dart';
import '../music/cover_crop.dart' show uprightPhoto;
import '../music/cover_tint.dart';
import '../onboarding/services.dart';
import '../../ui/tokens.dart';
import '../../phone/phone_details.dart' show PhoneTabsPill;

/// Whether the Library group shows: an admin (asked once per server
/// session).
final _admin = Expando<Future<bool>>();

Future<bool> canEditLibrary(Jellyfin jf) => _admin[jf] ??= jf.isAdmin().then(
  (a) => a,
  onError: (Object _) {
    _admin[jf] = null; // no answer: asked again next time
    return false;
  },
);

/// The Library group's rows for [item]'s pod settings. [close] closes a
/// pod menu first (a side panel stays, so Back returns to it); [changed]
/// reloads the page once something was saved. [heading]: under a Library
/// heading (when other settings come first).
List<PodMenuRow> libraryRows(
  BuildContext context,
  Jellyfin jf,
  MediaItem item, {
  required VoidCallback changed,
  VoidCallback? close,
  bool heading = true,
}) {
  Future<void> open(Widget sheet) async {
    close?.call();
    final saved = await showHonuSheet<bool>(context, sheet);
    if (saved ?? false) changed();
  }

  final identify = _identifyType(item);
  return [
    PodMenuRow(
      heading: heading ? 'Library' : null,
      label: 'Edit details',
      more: true,
      onSelect: () => open(_EditDetails(jf: jf, item: item)),
    ),
    PodMenuRow(
      label: 'Images',
      more: true,
      onSelect: () => open(_Images(jf: jf, item: item)),
    ),
    if (identify != null)
      PodMenuRow(
        label: 'Find the right match',
        more: true,
        onSelect: () => open(_Identify(jf: jf, item: item, type: identify)),
      ),
    PodMenuRow(
      label: 'Refresh details',
      more: true,
      onSelect: () => open(_Refresh(jf: jf, item: item)),
    ),
  ];
}

/// Edit one song's details (its menu, for admins): true once saved.
Future<bool?> showEditSong(BuildContext context, Jellyfin jf, MediaItem song) =>
    showHonuSheet<bool>(context, _EditDetails(jf: jf, item: song));

/// Jellyfin's match search for [item]'s kind; null where it isn't worth
/// showing: episodes and songs have none, and music and books need extra
/// server plugins that most servers lack (they find nothing without them).
String? _identifyType(MediaItem item) => switch (item.type) {
  'Movie' || 'Series' || 'BoxSet' => item.type,
  _ => null,
};

/// A save worked: the pages showing it load it again (see ReloadOnSave).
/// Only after the server took it, never for a failed or cancelled one.
void _announceSaved() => refreshPages.value++;

/// A saved [record]'s words onto a copy already on screen, so it reads
/// right before its page reloads (Now Playing, the queue). The artists go
/// by name only (their ids come with the next load).
void _showEdits(MediaItem copy, Map<String, dynamic> record) {
  for (final key in const [
    'Name',
    'ForcedSortName',
    'ProductionYear',
    'OfficialRating',
    'Genres',
    'CommunityRating',
    'Overview',
    'Album',
    'IndexNumber',
    'ParentIndexNumber',
  ]) {
    if (record.containsKey(key)) copy.raw[key] = record[key];
  }
  if (record['ArtistItems'] case final List artists) {
    copy.raw['Artists'] = [for (final a in artists) (a as Map)['Name']];
  }
  if (record['AlbumArtists'] case final List artists when artists.isNotEmpty) {
    copy.raw['AlbumArtist'] = (artists.first as Map)['Name'];
  }
}

bool _isMusic(MediaItem item) =>
    item.type == 'MusicAlbum' ||
    item.type == 'MusicArtist' ||
    item.type == 'Audio';

// --- Refresh metadata ----------------------------------------------------

/// Fetch the details again: keeping what's there (your edits) and filling
/// in only what's missing, or replacing everything from the sources.
class _Refresh extends StatefulWidget {
  const _Refresh({required this.jf, required this.item});
  final Jellyfin jf;
  final MediaItem item;

  @override
  State<_Refresh> createState() => _RefreshState();
}

class _RefreshState extends State<_Refresh> {
  bool _replace = false;
  bool _busy = false;
  String? _problem;

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await widget.jf.refreshItem(widget.item.id, replace: _replace);
      // The server works on it for a moment; then the pages show it.
      await Future<void>.delayed(const Duration(seconds: 4));
      _announceSaved();
      if (mounted) Navigator.of(context).pop(true);
    } on JellyfinException {
      if (mounted) {
        setState(() {
          _busy = false;
          _problem = 'Couldn’t save this. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget note(String text) => Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 14),
      child: Text(
        text,
        style: HonuText.bodySmall.copyWith(color: c.textSecondary),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HonuSheetHeader(eyebrow: widget.item.title, title: 'Refresh details'),
        const SizedBox(height: 20),
        Text(
          'Fetches the title, description, cast and images again from the '
          'internet.',
          style: HonuText.bodySmall.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: 28),
        const SheetLabel('Your edits'),
        HonuSheetRow(
          label: 'Keep my edits',
          autofocus: true,
          trailing: SheetRadio(!_replace),
          chosen: !_replace,
          onSelect: () => setState(() => _replace = false),
        ),
        note(
          'Anything you changed here stays. Only empty details are filled in.',
        ),
        HonuSheetRow(
          label: 'Replace everything',
          trailing: SheetRadio(_replace),
          chosen: _replace,
          onSelect: () => setState(() => _replace = true),
        ),
        note(
          'Your changes are lost; titles, descriptions and images come back '
          'as they are online.',
        ),
        const SizedBox(height: 16),
        _Buttons(save: _busy ? 'Refreshing…' : 'Refresh', onSave: _refresh),
        if (_problem case final p?) ...[
          const SizedBox(height: 16),
          Text(p, style: HonuText.bodySmall.copyWith(color: c.error)),
        ],
      ],
    );
  }
}

/// A sheet's two buttons, side by side: the action and Cancel.
class _Buttons extends StatelessWidget {
  const _Buttons({required this.save, required this.onSave});
  final String save;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) => RowBleed(
    child: Row(
      spacing: 16,
      children: [
        Expanded(
          child: HonuButton(label: save, stretch: true, onPressed: onSave),
        ),
        Expanded(
          child: HonuButton(
            label: 'Cancel',
            stretch: true,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ),
      ],
    ),
  );
}

/// Whether [bytes] are a PNG (by its signature, not the file's name: the
/// phone's photos name files their own way).
bool isPng(List<int> bytes) =>
    bytes.length > 3 &&
    bytes[0] == 0x89 &&
    bytes[1] == 0x50 &&
    bytes[2] == 0x4E &&
    bytes[3] == 0x47;

// --- Edit details (D13) ---------------------------------------------------

class _EditDetails extends StatefulWidget {
  const _EditDetails({required this.jf, required this.item});
  final Jellyfin jf;
  final MediaItem item;

  @override
  State<_EditDetails> createState() => _EditDetailsState();
}

class _EditDetailsState extends State<_EditDetails> {
  Map<String, dynamic>? _record;
  List<String> _ratings = const [];
  final _title = TextEditingController();
  final _sort = TextEditingController();
  final _year = TextEditingController();
  final _score = TextEditingController();
  final _overview = TextEditingController();
  final _genre = TextEditingController();
  // A song's own.
  final _artists = TextEditingController();
  final _album = TextEditingController();
  final _albumArtist = TextEditingController();
  final _track = TextEditingController();
  final _disc = TextEditingController();
  late final bool _song = widget.item.type == 'Audio';
  String? _rating;
  List<String> _genres = [];
  bool _busy = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (record, ratings) = await (
        widget.jf.itemRecord(widget.item.id),
        widget.jf.ratingOptions(widget.item.id),
      ).wait;
      if (!mounted) return;
      setState(() {
        _record = record;
        _ratings = ratings;
        _title.text = record['Name'] as String? ?? '';
        _sort.text =
            record['ForcedSortName'] as String? ??
            record['SortName'] as String? ??
            '';
        _year.text = '${record['ProductionYear'] ?? ''}';
        _score.text = '${record['CommunityRating'] ?? ''}';
        _overview.text = record['Overview'] as String? ?? '';
        _rating = record['OfficialRating'] as String?;
        _genres = [...(record['Genres'] as List? ?? const []).cast<String>()];
        String names(String key) => [
          for (final a in (record[key] as List? ?? const []))
            a is Map ? a['Name'] as String? ?? '' : '$a',
        ].where((n) => n.isNotEmpty).join(', ');
        _artists.text = names('ArtistItems');
        _albumArtist.text = names('AlbumArtists');
        _album.text = record['Album'] as String? ?? '';
        _track.text = '${record['IndexNumber'] ?? ''}';
        _disc.text = '${record['ParentIndexNumber'] ?? ''}';
      });
    } on Object {
      if (mounted) setState(() => _problem = 'Couldn’t load the details.');
    }
  }

  @override
  void dispose() {
    for (final c in [
      _title,
      _sort,
      _year,
      _score,
      _overview,
      _genre,
      _artists,
      _album,
      _albumArtist,
      _track,
      _disc,
    ]) {
      c.dispose();
    }
    _genreNode.dispose();
    _plusNode.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final record = _record;
    if (record == null || _busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final sort = _sort.text.trim();
    record
      ..['Name'] = _title.text.trim()
      ..['ForcedSortName'] = sort.isEmpty ? null : sort
      ..['ProductionYear'] = int.tryParse(_year.text.trim())
      ..['OfficialRating'] = _rating
      ..['Genres'] = _genres;
    if (_hasScore) {
      record['CommunityRating'] = double.tryParse(_score.text.trim());
    }
    if (_hasOverview) record['Overview'] = _overview.text.trim();
    if (_song) {
      // The server takes artists by name ("A, B" as typed).
      List<Map<String, String>> names(TextEditingController t) => [
        for (final n in t.text.split(','))
          if (n.trim().isNotEmpty) {'Name': n.trim()},
      ];
      record
        ..['ArtistItems'] = names(_artists)
        ..['AlbumArtists'] = names(_albumArtist)
        ..['Album'] = _album.text.trim()
        ..['IndexNumber'] = int.tryParse(_track.text.trim())
        ..['ParentIndexNumber'] = int.tryParse(_disc.text.trim());
    }
    final music = HonuServices.maybeOf(context)?.music;
    try {
      await widget.jf.saveItem(widget.item.id, record);
      // What's playing shows it at once (the queue holds its own copies);
      // the pages load it again.
      for (final copy in [widget.item, ...?music?.queue]) {
        if (copy.id == widget.item.id) _showEdits(copy, record);
      }
      _announceSaved();
      if (mounted) Navigator.of(context).pop(true);
    } on JellyfinException {
      if (mounted) {
        setState(() {
          _busy = false;
          _problem = 'Couldn’t save this. Try again.';
        });
      }
    }
  }

  Future<void> _pickRating() async {
    final picked = await showHonuSheet<String>(
      context,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          const HonuSheetHeader(eyebrow: 'Edit details', title: 'Rating'),
          const SizedBox(height: 16),
          for (final r in ['', ..._ratings])
            HonuSheetRow(
              label: r.isEmpty ? 'None' : r,
              chosen: r == (_rating ?? ''),
              trailing: SheetRadio(r == (_rating ?? '')),
              autofocus: r == (_rating ?? ''),
              onSelect: () => Navigator.of(context).pop(r),
            ),
        ],
      ),
    );
    if (picked != null && mounted) {
      setState(() => _rating = picked.isEmpty ? null : picked);
    }
  }

  void _addGenre(String g) {
    final name = g.trim();
    setState(() {
      if (name.isNotEmpty && !_genres.contains(name)) {
        _genres = [..._genres, name];
      }
      _adding = false;
    });
    _genre.clear();
    // The field went away: back to +, for another.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _plusNode.requestFocus();
    });
  }

  /// Scores are for films and shows; music has no description either.
  late final bool _hasScore =
      !_isMusic(widget.item) && widget.item.type != 'Book';
  late final bool _hasOverview = !_isMusic(widget.item);

  /// The new genre's field shows (after +, until it's added).
  bool _adding = false;
  final _genreNode = FocusNode();
  final _plusNode = FocusNode();

  void _startGenre() {
    if (_adding && _genre.text.trim().isNotEmpty) {
      _addGenre(_genre.text);
      return;
    }
    setState(() => _adding = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _genreNode.requestFocus();
      // TV: straight to the keyboard.
      if (!desktopLayout) {
        SheetKeyboard.of(_genreNode.context ?? context)
            ?.show(_genre, _genreNode, onDone: _addGenre);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget field(String label, TextEditingController text) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SheetLabel(label),
        SheetField(label: label, controller: text),
      ],
    );
    final genres = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SheetLabel('Genres'),
        RowBleed(
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final g in _genres)
                HonuChip(
                  label: g,
                  icon: HonuIcons.close,
                  semanticLabel: 'Remove $g',
                  selected: false,
                  onPressed: () =>
                      setState(() => _genres = [..._genres]..remove(g)),
                ),
              if (_adding)
                SheetField(
                  label: 'Genre',
                  controller: _genre,
                  focusNode: _genreNode,
                  width: 260,
                  onDone: _addGenre,
                ),
              HonuIconButton(
                icon: HonuIcons.plus,
                semanticLabel: 'Add a genre',
                focusNode: _plusNode,
                diameter: phoneLayout ? 68 : 56, // 44 on a phone
                onPressed: _startGenre,
              ),
            ],
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 24,
      children: [
        HonuSheetHeader(eyebrow: widget.item.title, title: 'Edit details'),
        if (_record == null && _problem == null)
          Text(
            HonuText.label('Loading…'),
            style: HonuText.labelStyle.copyWith(color: c.textOnPlastic),
          ),
        if (_record != null && _song) ...[
          field('Title', _title),
          RowBleed(
            child: Row(
              spacing: 16,
              children: [
                Expanded(child: field('Artists', _artists)),
                Expanded(child: field('Album artist', _albumArtist)),
              ],
            ),
          ),
          field('Album', _album),
          RowBleed(
            child: Row(
              spacing: 16,
              children: [
                Expanded(child: field('Track', _track)),
                Expanded(child: field('Disc', _disc)),
                Expanded(child: field('Year', _year)),
              ],
            ),
          ),
          genres,
          if (_problem case final p?)
            Text(p, style: HonuText.bodySmall.copyWith(color: c.error)),
          _Buttons(save: _busy ? 'Saving…' : 'Save', onSave: _save),
        ] else if (_record != null) ...[
          field('Title', _title),
          field('Sort title', _sort),
          RowBleed(
            child: Row(
              spacing: 16,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: field('Year', _year)),
                if (_hasScore) Expanded(child: field('Score', _score)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SheetLabel('Rating'),
                      SheetPicker(
                        label: 'Rating',
                        value: _rating ?? 'None',
                        onSelect: _pickRating,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          genres,
          if (_hasOverview)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SheetLabel('Overview'),
                SheetField(label: 'Overview', controller: _overview, lines: 5),
              ],
            ),
          if (_problem case final p?)
            Text(p, style: HonuText.bodySmall.copyWith(color: c.error)),
          _Buttons(save: _busy ? 'Saving…' : 'Save', onSave: _save),
        ] else if (_problem case final p?)
          Text(p, style: HonuText.bodySmall.copyWith(color: c.error)),
      ],
    );
  }
}

// --- Images (D14) ---------------------------------------------------------

class _Images extends StatefulWidget {
  const _Images({required this.jf, required this.item});
  final Jellyfin jf;
  final MediaItem item;

  @override
  State<_Images> createState() => _ImagesState();
}

class _ImagesState extends State<_Images> {
  /// The kinds of picture this item has, by Jellyfin type and name.
  late final Map<String, String> _types = switch (widget.item.type) {
    'MusicAlbum' || 'Book' => const {'Primary': 'Cover'},
    'MusicArtist' => const {'Primary': 'Picture'}, // no page shows a backdrop
    _ => const {'Primary': 'Poster', 'Backdrop': 'Backdrop', 'Logo': 'Logo'},
  };
  late String _type = _types.keys.first;
  Future<List<({String url, int? width, int? height, String source})>>? _found;
  String? _saving;
  String? _problem;

  /// Album covers and artist pictures are square.
  late final bool _square = _isMusic(widget.item);

  @override
  void initState() {
    super.initState();
    _search();
    _loadCurrent();
  }

  void _search() => _found = widget.jf
      .remoteImages(widget.item.id, _type)
      .catchError(
        (Object _) =>
            <({String url, int? width, int? height, String source})>[],
      );

  Future<void> _use(String url) async {
    if (_saving != null) return;
    setState(() {
      _saving = url;
      _problem = null;
    });
    try {
      await _save(() => widget.jf.useRemoteImage(widget.item.id, _type, url));
      _repainted();
      if (mounted) Navigator.of(context).pop(true);
    } on JellyfinException {
      if (mounted) {
        setState(() {
          _saving = null;
          _problem = 'That one didn’t save. Try another.';
        });
      }
    }
  }

  /// A new cover or artist picture replaces the one in the music folder, so
  /// a library scan can't bring the old one back (see [Jellyfin.replaceImage]).
  Future<void> _save(Future<void> Function() save) =>
      _square && _type == 'Primary'
      ? widget.jf.replaceImage(widget.item.id, _type, save)
      : save();

  /// Your own picture: from the phone's photos, or a file on a computer.
  Future<void> _upload() async {
    if (_saving != null) return;
    final XFile? file;
    try {
      // The photos hand back a PNG as PNG (a logo keeps its see-through
      // parts) and anything else as JPEG, untouched: no size cap, no
      // recompressing (but a turned photo: [uprightPhoto]).
      file = onPhone
          ? await ImagePicker().pickImage(source: ImageSource.gallery)
          : await openFile(
              acceptedTypeGroups: const [
                XTypeGroup(label: 'Images', extensions: ['jpg', 'jpeg', 'png']),
              ],
            );
    } on Object {
      if (mounted) setState(() => _problem = 'Your pictures didn’t open.');
      return;
    }
    if (file == null || !mounted) return;
    setState(() {
      _saving = 'upload';
      _problem = null;
    });
    try {
      final bytes = await uprightPhoto(await file.readAsBytes());
      await _save(
        () => widget.jf.uploadImage(
          widget.item.id,
          _type,
          bytes,
          png: isPng(bytes),
        ),
      );
      _repainted();
      if (mounted) Navigator.of(context).pop(true);
    } on Object {
      if (mounted) {
        setState(() {
          _saving = null;
          _problem = 'That picture didn’t upload. Try another.';
        });
      }
    }
  }

  /// A new picture: every page reloads (the Music grid's CDs too); a new
  /// main one's colour comes from the picture itself.
  void _repainted() {
    if (_type == 'Primary') repainted.add(widget.item.id);
    _announceSaved();
  }

  /// The pictures it has now (several backdrops), with their sizes.
  List<({String type, int index, String tag, int? width, int? height})>?
  _current;

  /// Something was removed: the page refreshes when the sheet closes.
  bool _edited = false;

  Future<void> _loadCurrent() async {
    try {
      final all = await widget.jf.itemImages(widget.item.id);
      if (mounted) setState(() => _current = all);
    } on JellyfinException {
      if (mounted) setState(() => _current = const []);
    }
  }

  Future<void> _remove(int index) async {
    if (!await askFirst(
      context,
      eyebrow: widget.item.name,
      title: 'Delete this picture?',
      body: 'It goes from the server, for everyone.',
      yes: 'Delete it',
    )) {
      return;
    }
    try {
      await widget.jf.deleteImage(widget.item.id, _type, index);
      _edited = true;
      _repainted();
    } on JellyfinException {
      if (mounted) {
        setState(() => _problem = 'Couldn’t change the picture. Try again.');
      }
    }
    await _loadCurrent();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final now = [
      for (final i
          in _current ??
              const <
                ({String type, int index, String tag, int? width, int? height})
              >[])
        if (i.type == _type) i,
    ];
    // Something removed: closing the sheet refreshes the page.
    return PopScope(
      canPop: !_edited,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) Navigator.of(context).pop(true);
      },
      // Bumpers: the next or previous kind (Poster, Backdrop, Logo).
      child: TabSwitcher(
        onStep: (step) {
          final kinds = _types.keys.toList();
          final i = kinds.indexOf(_type) + step;
          if (i < 0 || i >= kinds.length) return;
          setState(() {
            _type = kinds[i];
            _search();
          });
        },
        // Posters three across, wide pictures two, filling the sheet.
        child: LayoutBuilder(
          builder: (context, box) {
            final cols = _type == 'Primary' ? 3 : 2;
            const gap = 16.0;
            final tileW = ((box.maxWidth - gap * (cols - 1)) / cols)
                .floorToDouble();
            final tileH = _type == 'Logo'
                ? tileW * 0.3
                : _type != 'Primary'
                ? tileW * 9 / 16
                : _square
                ? tileW
                : tileW * 1.5;
            Widget grid(List<Widget> tiles) => SizedBox(
              width: double.infinity,
              child: RowStart.keepColumn(
                Wrap(spacing: gap, runSpacing: gap, children: tiles),
              ),
            );
            void choose(String t) => setState(() {
              _type = t;
              _search();
            });
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 20,
              children: [
                HonuSheetHeader(eyebrow: widget.item.title, title: 'Images'),
                if (_types.length > 1)
                  if (phoneLayout)
                    // Music's and Books' tab bar, across the panel; in its
                    // scaled-down canvas.
                    SizedBox(
                      width: double.infinity,
                      child: FittedBox(
                        child: SizedBox(
                          width: box.maxWidth * SidePanel.phoneScale,
                          child: PhoneTabsPill(
                            fill: true,
                            margin: 0,
                            tabs: [
                              for (final t in _types.entries) (t.key, t.value),
                            ],
                            chosen: _type,
                            onChoose: choose,
                          ),
                        ),
                      ),
                    )
                  else
                    RowBleed(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: HonuSegmented<String>(
                          options: _types,
                          selected: _type,
                          tint: blurHashColour(widget.item.artBlurHash),
                          onChanged: choose,
                        ),
                      ),
                    ),
                const SheetLabel('Current'),
                grid([
                  // Each picture it has and its size; hover (or focus) shows
                  // its trash button.
                  for (final (n, i) in now.indexed)
                    _CurrentImage(
                      name: '$_type ${n + 1} of ${now.length}',
                      url: widget.jf.itemImageUrl(
                        widget.item.id,
                        i.type,
                        i.index,
                        i.tag,
                        maxWidth: 400,
                      ),
                      headers: widget.jf.headers,
                      width: tileW,
                      height: tileH,
                      contain: _type == 'Logo',
                      size: i.width == null ? null : '${i.width} × ${i.height}',
                      onRemove: () => _remove(i.index),
                    ),
                  // Your own picture: a space its shape with a plus.
                  HonuFocusable(
                    semanticLabel: _saving == 'upload'
                        ? 'Uploading…'
                        : 'Upload your own',
                    onSelect: _upload,
                    builder: (context, focused) => Container(
                      width: tileW,
                      height: tileH,
                      decoration: BoxDecoration(
                        color: c.surfaceGlass,
                        border: Border.all(
                          color: focused ? c.focusFill : c.borderHairline,
                          width: focused ? 3 : 1,
                        ),
                      ),
                      child: Center(
                        child: _saving == 'upload'
                            ? Text(
                                HonuText.label('Uploading…'),
                                style: HonuText.labelStyle.copyWith(
                                  color: c.textTertiary,
                                ),
                              )
                            // A round plus (the add buttons stay circles).
                            : SizedBox.square(
                                dimension: 56,
                                child: PlasticControl(
                                  focused: focused,
                                  child: Center(
                                    child: HonuIcon(
                                      HonuIcons.plus,
                                      size: 24,
                                      color: focused
                                          ? c.focusOn
                                          : c.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ),
                ]),
                if (_problem case final p?)
                  Text(p, style: HonuText.bodySmall.copyWith(color: c.error)),
                FutureBuilder(
                  future: _found,
                  builder: (context, found) {
                    final images = found.data;
                    if (images == null) {
                      return Text(
                        HonuText.label('Asking the metadata sources…'),
                        style: HonuText.labelStyle.copyWith(
                          color: c.textTertiary,
                        ),
                      );
                    }
                    if (images.isEmpty) {
                      return Text(
                        'The sources have none for this.',
                        style: HonuText.body.copyWith(color: c.textSecondary),
                      );
                    }
                    final sources = {for (final i in images) i.source}
                        .join(' and ');
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SheetLabel('From $sources · ${images.length} found'),
                        grid([
                          for (final (n, i) in images.indexed)
                            HonuFocusable(
                              semanticLabel:
                                  'Use picture ${n + 1} of ${images.length}, '
                                  'from ${i.source}'
                                  '${i.width == null ? '' : ', ${i.width} by ${i.height}'}',
                              onSelect: () => _use(i.url),
                              builder: (context, focused) => Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 6,
                                children: [
                                  Container(
                                    width: tileW,
                                    height: tileH,
                                    foregroundDecoration: BoxDecoration(
                                      border: focused || _saving == i.url
                                          ? Border.all(
                                              color: c.focusFill,
                                              width: 3,
                                            )
                                          : null,
                                    ),
                                    color: c.surfaceGlass,
                                    child: Image(
                                      image: _Measured(
                                        i.url,
                                        (tileW * 2).round(),
                                        () {
                                          if (mounted) setState(() {});
                                        },
                                      ),
                                      fit: _type == 'Logo'
                                          ? BoxFit.contain
                                          : BoxFit.cover,
                                      errorBuilder: (_, _, _) =>
                                          const SizedBox(),
                                    ),
                                  ),
                                  Text(
                                    HonuText.label(
                                      _saving == i.url
                                          ? 'Saving…'
                                          : i.width != null
                                          ? '${i.width} × ${i.height}'
                                          : _Measured.sizes[i.url] ?? i.source,
                                    ),
                                    style: HonuText.labelStyle.copyWith(
                                      color: c.textTertiary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ]),
                      ],
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A picture the item has (Images, Figma D14): its size under it, and a
/// trash button over its corner while hovered or focused (always on a phone).
class _CurrentImage extends StatefulWidget {
  const _CurrentImage({
    required this.url,
    required this.headers,
    required this.width,
    required this.height,
    required this.contain,
    required this.size,
    required this.onRemove,
    required this.name,
  });

  /// Which one, out loud: "Backdrop 2 of 3".
  final String name;

  final String url;
  final Map<String, String> headers;
  final double width, height;
  final bool contain;
  final String? size;
  final VoidCallback onRemove;

  @override
  State<_CurrentImage> createState() => _CurrentImageState();
}

class _CurrentImageState extends State<_CurrentImage> {
  bool _hover = false;
  final _trash = FocusNode();

  @override
  void initState() {
    super.initState();
    _trash.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _trash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // A phone has no hover: its trash always shows.
    final shown = phoneLayout || _hover || _trash.hasFocus;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          SizedBox(
            width: widget.width,
            height: widget.height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: c.surfaceGlass,
                  child: Image.network(
                    semanticLabel: widget.name,
                    widget.url,
                    headers: widget.headers,
                    fit: widget.contain ? BoxFit.contain : BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox(),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: AnimatedOpacity(
                    opacity: shown ? 1 : 0,
                    duration: const Duration(milliseconds: 150),
                    // Over the picture, so on its own plastic.
                    child: HonuIconButton(
                      icon: HonuIcons.del,
                      diameter: phoneLayout ? 68 : 52,
                      semanticLabel: 'Remove ${widget.name}',
                      focusNode: _trash,
                      onPressed: widget.onRemove,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (widget.size case final s?)
            Text(
              HonuText.label(s),
              style: HonuText.labelStyle.copyWith(color: c.textTertiary),
            ),
        ],
      ),
    );
  }
}

// --- Identify (D15) -------------------------------------------------------

class _Identify extends StatefulWidget {
  const _Identify({required this.jf, required this.item, required this.type});
  final Jellyfin jf;
  final MediaItem item;
  final String type;

  @override
  State<_Identify> createState() => _IdentifyState();
}

class _IdentifyState extends State<_Identify> {
  late final _name = TextEditingController(text: widget.item.name);
  late final _year = TextEditingController(
    text: widget.item.year == null ? '' : '${widget.item.year}',
  );
  List<Map<String, dynamic>>? _results;
  int? _chosen;
  bool _replaceImages = true;
  bool _searching = false, _busy = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _name.dispose();
    _year.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    if (_name.text.trim().isEmpty) return;
    setState(() {
      _searching = true;
      _problem = null;
      _chosen = null;
    });
    try {
      final found = await widget.jf.identifySearch(
        widget.item.id,
        widget.type,
        _name.text.trim(),
        int.tryParse(_year.text.trim()),
      );
      if (mounted) setState(() => _results = found);
    } on JellyfinException {
      if (mounted) {
        setState(() => _problem = 'The sources didn’t answer. Try again.');
      }
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _apply() async {
    final results = _results, chosen = _chosen;
    if (results == null || chosen == null || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.jf.identifyApply(
        widget.item.id,
        results[chosen],
        replaceImages: _replaceImages,
      );
      // The server fetches the new details in the background.
      await Future<void>.delayed(const Duration(seconds: 3));
      _announceSaved();
      if (mounted) Navigator.of(context).pop(true);
    } on JellyfinException {
      if (mounted) {
        setState(() {
          _busy = false;
          _problem = 'Couldn’t save this match. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final results = _results;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 20,
      children: [
        HonuSheetHeader(
          eyebrow: widget.item.title,
          title: 'Find the right match',
        ),
        Text(
          'Find the right match in the metadata sources; its details and '
          'images replace these.',
          style: HonuText.bodySmall.copyWith(color: c.textSecondary),
        ),
        RowBleed(
          child: Row(
            spacing: 12,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SheetLabel('Name'),
                    SheetField(
                      label: 'Name',
                      controller: _name,
                      onDone: (_) => _search(),
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SheetLabel('Year'),
                    SheetField(
                      label: 'Year',
                      controller: _year,
                      onDone: (_) => _search(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        HonuButton(
          label: _searching ? 'Searching…' : 'Search',
          stretch: true,
          onPressed: _search,
        ),
        if (_problem case final p?)
          Text(p, style: HonuText.bodySmall.copyWith(color: c.error)),
        if (results != null && results.isEmpty && !_searching)
          Text(
            'No matches. Try fewer words, or no year.',
            style: HonuText.body.copyWith(color: c.textSecondary),
          ),
        if (results != null && results.isNotEmpty) ...[
          const SheetLabel('Matches'),
          for (final (i, r) in results.take(12).indexed)
            _Match(
              result: r,
              chosen: _chosen == i,
              onSelect: () => setState(() => _chosen = i),
            ),
          HonuSettingsRow(
            label: 'Replace all images',
            onSelect: () => setState(() => _replaceImages = !_replaceImages),
            on: _replaceImages,
            trailing: ExcludeFocus(
              child: HonuToggle(
                value: _replaceImages,
                semanticLabel: 'Replace all images',
                onChanged: (v) => setState(() => _replaceImages = v),
              ),
            ),
          ),
          HonuButton(
            label: _busy ? 'Matching…' : 'Use this match',
            stretch: true,
            onPressed: _chosen == null ? null : _apply,
          ),
        ],
      ],
    );
  }
}

class _Match extends StatelessWidget {
  const _Match({
    required this.result,
    required this.chosen,
    required this.onSelect,
  });
  final Map<String, dynamic> result;
  final bool chosen;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final image = result['ImageUrl'] as String?;
    final detail = [
      if (result['ProductionYear'] != null) '${result['ProductionYear']}',
      ?result['SearchProviderName'] as String?,
    ].join(' · ');
    return RowBleed(
      child: HonuFocusable(
        onSelect: onSelect,
        semanticLabel: '${result['Name'] ?? ''}, $detail',
        selected: chosen,
        builder: (context, focused) {
          final ink = focused ? c.focusOn : c.textPrimary;
          return CustomPaint(
            painter: focused ? PlasticFace.painter(context, radius: 20) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: RowBleed.by,
                vertical: 10,
              ),
              child: Row(
                spacing: 18,
                children: [
                  Container(
                    width: 52,
                    height: 78,
                    color: c.surfaceGlass,
                    child: image == null
                        ? null
                        : Image.network(
                            image,
                            fit: BoxFit.cover,
                            cacheWidth: 104,
                            errorBuilder: (_, _, _) => const SizedBox(),
                          ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(
                          result['Name'] as String? ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: HonuText.button.copyWith(color: ink),
                        ),
                        Text(
                          HonuText.label(detail),
                          style: HonuText.labelStyle.copyWith(
                            color: focused ? ink : c.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OnFocusFill(active: focused, child: SheetRadio(chosen)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// For pods without a settings menu of their own (an album that isn't
/// playing, an artist, a book): an admin on desktop gets a settings button
/// that opens just the Library group.
mixin LibraryMenu<T extends StatefulWidget> on State<T> {
  bool _libraryShown = false, _libraryOpen = false;
  final libraryButton = FocusNode();

  /// Whether the Library group shows here (an admin).
  bool get libraryShown => _libraryShown;

  void initLibrary(Jellyfin jf) => canEditLibrary(jf).then((ok) {
    if (ok && mounted) setState(() => _libraryShown = true);
  });

  /// Pulls the Library panel in (Settings on a pod of the page's own).
  void openLibrary() => setState(() => _libraryOpen = true);

  void closeLibrary() {
    if (!_libraryOpen) return;
    setState(() => _libraryOpen = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) libraryButton.requestFocus();
    });
  }

  /// The page under its [PanelHost]: sheets opened from here are panels.
  final _host = GlobalKey();

  List<PodMenuRow> _rows(Jellyfin jf, MediaItem item, VoidCallback changed) =>
      libraryRows(
        _host.currentContext ?? context,
        jf,
        item,
        changed: changed,
        heading: false,
      );

  /// The Library panel is open (the page behind takes no focus; the music
  /// disc hides under it).
  bool get libraryOpen => _libraryOpen;

  /// [page] with the Library side panel over it (Figma C01): Settings opens
  /// it beside the art; Back or a click on the art closes it. [settings]:
  /// the panel's own rows instead (a playlist's, for everyone), given the
  /// context its sheets open from as panels.
  Widget libraryHost(
    Jellyfin jf,
    MediaItem item,
    VoidCallback changed, {
    required Widget page,
    List<PodMenuRow> Function(BuildContext host)? settings,
  }) => PopScope(
    canPop: !_libraryOpen,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) closeLibrary();
    },
    child: PanelHost(
      covered: _libraryOpen,
      child: KeyedSubtree(
        key: _host,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(excluding: _libraryOpen, child: page),
            Material(
              type: MaterialType.transparency,
              child: PagePanel(
                onDismiss: closeLibrary,
                child: _libraryOpen
                    ? PodMenuPanel(
                        eyebrow: item.title,
                        title: settings == null ? 'Library' : 'Options',
                        rows: settings == null
                            ? _rows(jf, item, changed)
                            : settings(_host.currentContext ?? context),
                        onBack: closeLibrary,
                        onDownFromLast: () {},
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  /// The settings button for admins (or everyone: [always]); otherwise the
  /// space it would take (the pod's line stays centred).
  Widget? librarySettingsButton({bool always = false}) =>
      _libraryShown || always
      ? PodButton(
          icon: HonuIcons.settings,
          semanticLabel: always ? 'Playlist options' : 'Options',
          selected: _libraryOpen,
          focusNode: libraryButton,
          onPressed: () => _libraryOpen ? closeLibrary() : openLibrary(),
        )
      : null;

  @override
  void dispose() {
    libraryButton.dispose();
    super.dispose();
  }
}

/// A found picture, decoded small for its tile, that notes its full size
/// as it decodes: music and book sources don't say it (film ones do).
class _Measured extends ImageProvider<NetworkImage> {
  const _Measured(this.url, this.width, this.measured);
  final String url;
  final int width;
  final VoidCallback measured;

  /// Each picture's "width × height", once decoded (kept for a cache hit,
  /// which doesn't decode again).
  static final sizes = <String, String>{};

  @override
  Future<NetworkImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(NetworkImage(url));

  @override
  ImageStreamCompleter loadImage(
    NetworkImage key,
    ImageDecoderCallback decode,
  ) => key.loadImage(
    key,
    (buffer, {getTargetSize}) => decode(
      buffer,
      getTargetSize: (w, h) {
        sizes[url] = '$w × $h';
        measured();
        return TargetImageSize(width: w < width ? w : width);
      },
    ),
  );
}
