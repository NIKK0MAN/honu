// A book on a phone (Figma M11): the cover standing over its own colour,
// then title, author · year and the description. The TV's pod: Read in the
// circle; favourite, your place, file type and length in the pill.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../features/downloads/download_parts.dart';

import '../features/open_page.dart';
import '../core/layout_mode.dart' show isTablet;
import '../features/playback/play.dart';

import '../ui/reload_on_save.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../features/books/book_pages.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_ui.dart';

class PhoneBookDetails extends StatefulWidget {
  const PhoneBookDetails({
    super.key,
    required this.jellyfin,
    required this.book,
  });
  final Jellyfin jellyfin;
  final MediaItem book;

  @override
  State<PhoneBookDetails> createState() => _PhoneBookDetailsState();
}

class _PhoneBookDetailsState extends State<PhoneBookDetails> with ReloadOnSave {
  @override
  void reloadSaved() => _loadBook();

  Jellyfin get _jf => widget.jellyfin;
  late MediaItem _book = widget.book;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _loadBook();
  }

  void _loadBook() => _jf
      .item(_book.id)
      .then(
        (b) => mounted ? setState(() => _book = b) : null,
        onError: (_) {}, // the shelf's copy still shows
      );

  Future<void> _favourite() => toggleFavourite(_jf, _book, () {
    if (mounted) setState(() {});
  });

  Future<void> _read() async {
    if (_book.bookFormat != 'EPUB' && _book.bookFormat != 'PDF') {
      setState(() => _problem = 'Honu reads EPUB and PDF books.');
      return;
    }
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => readerPage(_jf, _book)));
    if (mounted) setState(() {}); // your new place, in the pod
  }

  /// The cover (2:3) whole on its colour, as big as the room lets it: as
  /// tall as a movie's art on a phone (420 under the status bar).
  Widget _art(BuildContext context) => ColoredBox(
    color:
        blurHashColour(_book.artBlurHash) ??
        // Over the ground: beside the page there is nothing else behind it.
        Color.alphaBlend(context.colors.surfaceGlass, context.colors.ground),
    child: Padding(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
      child: LayoutBuilder(
        builder: (context, box) {
          final h = math.min(
            box.maxHeight * (isTablet ? 0.88 : 328 / 420),
            // Beside the page, the desktop's share of the panel.
            box.maxWidth *
                (PhoneArtPage.side(context) > 0 ? 0.64 : 0.8) *
                3 /
                2,
          );
          return Center(
            child: SizedBox(
              width: h * 2 / 3,
              height: h,
              child: _book.cover == null
                  ? null
                  : DecoratedBox(
                      decoration: const BoxDecoration(
                        boxShadow: [
                          BoxShadow(
                            color: Color(0x66000000),
                            offset: Offset(0, 12),
                            blurRadius: 24,
                          ),
                        ],
                      ),
                      child: PhoneArt(
                        jellyfin: _jf,
                        item: _book,
                        image: _book.cover,
                        width: h * 2 / 3,
                      ),
                    ),
            ),
          );
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) =>
      PhoneArtPage(art: _art(context), builder: _page);

  Widget _page(BuildContext context) {
    final c = context.colors;
    final book = _book;
    final top = MediaQuery.paddingOf(context).top;
    final tint = blurHashColour(book.artBlurHash);
    return Scaffold(
      body: Stack(
        children: [
          ListView(
            padding: EdgeInsets.only(bottom: phoneBottomRoom(context)),
            children: [
              SizedBox(
                height: PhoneArtPage.beside(context) != null
                    ? top + 8
                    : phoneWide(context)
                    ? PhoneArtPage.topArt(context)
                    : 420 + top,
                child: PhoneArtPage.beside(context) != null
                    ? null
                    : _art(context),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text(
                      book.title,
                      style: HonuPhoneText.title.copyWith(color: c.textPrimary),
                    ),
                    Text(
                      HonuText.label(
                        [
                          ?book.author,
                          if (book.year != null) '${book.year}',
                        ].join(' · '),
                      ),
                      style: HonuPhoneText.meta.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                    if (book.bookSeries case final s?)
                      Text(
                        s.number == null
                            ? s.name
                            : '${s.name} · Book ${s.number}',
                        style: HonuPhoneText.body.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    if (_problem case final p?)
                      Text(
                        p,
                        style: HonuPhoneText.body.copyWith(color: c.error),
                      ),
                    if (book.overview case final overview?) ...[
                      const SizedBox(height: 10),
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: phoneReadingWidth,
                        ),
                        child: Text(
                          overview,
                          style: HonuPhoneText.body.copyWith(
                            height: 1.45,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const PhoneClockShade(),
          Positioned(
            left: phonePodSide(context),
            right: phonePodSide(context),
            bottom: phoneFloor(context),
            child: LayoutBuilder(
              builder: (context, box) => PhonePod(
                width: box.maxWidth,
                nest: true,
                pod: HonuPod(
                  tint: tint,
                  circle: PodCircleButton(
                    icon: HonuIcons.book,
                    semanticLabel: 'Read',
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
                      DownloadButton(jellyfin: widget.jellyfin, items: [book]),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
