// A book (Figma 12b): the same split as an album. The
// cover stands on the left half, over its own colour; on the right, the
// year, title, author, series and description. The pod: Read in the circle;
// download, favourite, your place, file type and length in the pill.
// Read opens EPUBs and PDFs in the skim reader.
import 'package:material_ui/material_ui.dart';

import '../downloads/download_parts.dart';
import '../open_page.dart';
import '../playback/play.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../ui/blurhash.dart';
import '../../ui/controls.dart';
import '../../ui/fitted_title.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/long_text.dart';
import '../../ui/message.dart';
import '../../ui/pod.dart';
import '../../ui/pod_lane.dart';
import '../../ui/sheet.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../music/cover_tint.dart';
import '../library/edit_item.dart';
import '../onboarding/services.dart';
import 'book_files.dart';
import 'book_pages.dart';

class BookPage extends StatefulWidget {
  const BookPage({super.key, required this.jellyfin, required this.book});
  final Jellyfin jellyfin;
  final MediaItem book;

  @override
  State<BookPage> createState() => _BookPageState();
}

class _BookPageState extends State<BookPage> with LibraryMenu<BookPage> {
  bool _overArt = false; // the back button shows (desktop)
  Jellyfin get _jf => widget.jellyfin;
  late MediaItem _book = widget.book;
  final _playNode = FocusNode();

  /// The book in full (publisher, ISBN): the shelf's copy has less.
  MediaItem? _full;

  @override
  void initState() {
    super.initState();
    initLibrary(_jf);
    _loadFull();
    refreshPages.addListener(_loadFull);
  }

  Future<void> _loadFull() async {
    try {
      final b = await _jf.item(_book.id);
      // The page shows the fresh copy (edits, a new cover).
      if (mounted) setState(() => _full = _book = b);
    } on JellyfinException {
      // Without it, no publisher or ISBN line.
    }
  }

  @override
  void dispose() {
    refreshPages.removeListener(_loadFull);
    _playNode.dispose();
    super.dispose();
  }

  Future<void> _favourite() => toggleFavourite(_jf, _book, () {
    if (mounted) setState(() {});
  });

  void _say(String title, String body) => showHonuSheet<void>(
    context,
    HonuMessage(icon: HonuIcons.book, compact: true, title: title, body: body),
  );

  /// Read: EPUBs and PDFs open in the reader; your place comes back after.
  Future<void> _read() async {
    if (_book.bookFormat != 'EPUB' && _book.bookFormat != 'PDF') {
      _say(
        'Can’t read this here',
        'Honu reads EPUB and PDF books. Download this one to keep a copy.',
      );
      return;
    }
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => readerPage(_jf, _book)));
    if (mounted) setState(() {}); // your new place, in the pod
  }

  /// The desktop: kept in Honu to read offline, or a file of your own.
  void _pickDownload() {
    final keep = downloadChoice(_jf, [_book]);
    showHonuSheet<void>(
      context,
      Builder(
        builder: (sheet) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            HonuSheetHeader(eyebrow: _book.name, title: 'Download'),
            const SizedBox(height: 16),
            for (final (icon, label, act) in [
              (keep.icon, keep.label, keep.act),
              (HonuIcons.book, 'Save a copy as a file', _download),
            ])
              HonuSheetRow(
                label: label,
                icon: icon,
                danger: keep.danger && icon == keep.icon,
                autofocus: icon == keep.icon,
                onSelect: () {
                  Navigator.of(sheet).pop();
                  act();
                },
              ),
          ],
        ),
      ),
    );
  }

  /// Download: a copy to keep.
  Future<void> _download() async {
    try {
      final file = await saveBookCopy(_jf, _book);
      if (mounted && file != null) _say('Downloaded', 'Saved to ${file.path}');
    } on Object {
      if (mounted) {
        _say('Couldn’t download', 'Check the connection and try again.');
      }
    }
  }

  // Beside the art, the page takes its colour.
  @override
  Widget build(BuildContext context) =>
      ArtGround(tint: blurHashColour(_book.artBlurHash), builder: _page);

  Widget _page(BuildContext context) {
    final c = context.colors;
    final book = _book;
    final cover = book.cover;
    final series = book.bookSeries;
    return libraryHost(
      _jf,
      _book,
      _loadFull,
      page: PodPage(
        lane: HonuServices.maybeOf(context)?.lane,
        mode: libraryOpen ? LaneMode.hidden : LaneMode.nested,
        child: PodJump(
          play: _playNode,
          child: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                // The left half in the cover's own (softened) colour, the
                // cover standing on it like a book.
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: artSide(context),
                  child: MouseRegion(
                    onEnter: (_) => setState(() => _overArt = true),
                    onExit: (_) => setState(() => _overArt = false),
                    child: FutureBuilder<Color?>(
                      future: coverTint(_jf, book),
                      builder: (context, tint) {
                        final hsl = HSLColor.fromColor(
                          tint.data ?? c.surfaceGlass,
                        );
                        return ColoredBox(
                          color: hsl
                              .withSaturation(hsl.saturation.clamp(0, 0.3))
                              .withLightness(0.3)
                              .toColor(),
                          child: Center(
                            child: Container(
                              width: 440,
                              height: 660,
                              decoration: BoxDecoration(
                                color: c.surfaceGlass,
                                boxShadow: HonuEffects.lift(c),
                              ),
                              child: cover == null
                                  ? null
                                  : HonuImage(
                                      url: _jf.fullImageUrl(cover),
                                      headers: _jf.headers,
                                      width: null, // full quality
                                      blurHash: book.blurHash(cover),
                                    ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                Positioned(
                  left: backLeft,
                  top: 60,
                  child: HoverReveal(
                    shown: _overArt,
                    child: HonuIconButton(
                      icon: HonuIcons.back,
                      // Takes the art's colour, as the pod does.
                      tint: blurHashColour(_book.artBlurHash),
                      semanticLabel: 'Back',
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  ),
                ),
                Positioned(
                  left: besideArt(context),
                  right: podRight(context),
                  top: HonuSpace.besideBack,
                  bottom: podTopFromBottom + 40,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (book.year case final year?) ...[
                        Text(
                          '$year',
                          style: HonuText.labelStyle.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 20),
                      ],
                      FittedTitle(book.name, color: c.textPrimary),
                      const SizedBox(height: 20),
                      if (book.author case final author?)
                        Text(
                          author,
                          style: HonuText.body.copyWith(color: c.textPrimary),
                        ),
                      if (series != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          HonuText.label(
                            series.number == null
                                ? series.name
                                : '${series.name} · book ${series.number}',
                          ),
                          style: HonuText.labelStyle.copyWith(
                            color: c.textTertiary,
                          ),
                        ),
                      ],
                      // Publisher and ISBN, when the metadata
                      // has them.
                      if ([
                            ...?_full?.studios.take(1),
                            if (_full?.isbn case final isbn?) 'ISBN $isbn',
                          ]
                          case final facts when facts.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          HonuText.label(facts.join(' · ')),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: HonuText.labelStyle.copyWith(
                            color: c.textTertiary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 32),
                      if (book.overview case final overview?)
                        Flexible(
                          child: LongText(
                            overview,
                            lines: 8,
                            style: HonuText.bodyMedium,
                          ),
                        ),
                    ],
                  ),
                ),
                Positioned(
                  right: podRight(context),
                  bottom: 50,
                  child: HonuPod(
                    // Admins: Settings opens the Library panel (D12, C01).
                    tint: blurHashColour(_book.artBlurHash),
                    circle: PodCircleButton(
                      icon: HonuIcons.book,
                      semanticLabel: 'Read',
                      autofocus: true,
                      focusNode: _playNode,
                      onPressed: _read,
                    ),
                    content: Row(
                      spacing: 8,
                      children: [
                        PodButton(
                          icon: HonuIcons.heart,
                          semanticLabel: book.isFavorite
                              ? 'Remove from favourites'
                              : 'Add to favourites',
                          selected: book.isFavorite,
                          onPressed: _favourite,
                        ),
                        Expanded(
                          child: Center(
                            child: BookPodText(jellyfin: _jf, book: book),
                          ),
                        ),
                        if (canDownload)
                          DownloadButton(
                            jellyfin: _jf,
                            items: [_book],
                            onPressed: _pickDownload,
                          )
                        else
                          PodButton(
                            icon: HonuIcons.download,
                            semanticLabel: 'Download',
                            onPressed: _download,
                          ),
                        ?librarySettingsButton(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
