// A book on a phone (Figma M11): the cover standing over its own colour,
// then title, author · format · year and the description. The TV's pod:
// Read in the circle; favourite and your place in the pill.
import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../features/books/reader_page.dart';
import '../features/onboarding/services.dart';
import '../ui/blurhash.dart';
import '../ui/icons.dart';
import '../ui/pod.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_downloads.dart';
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

class _PhoneBookDetailsState extends State<PhoneBookDetails> {
  Jellyfin get _jf => widget.jellyfin;
  late MediaItem _book = widget.book;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _jf
        .item(_book.id)
        .then(
          (b) => mounted ? setState(() => _book = b) : null,
          onError: (_) {}, // the shelf's copy still shows
        );
  }

  Future<void> _favourite() async {
    final on = !_book.isFavorite;
    setState(() => _book.setUserData(favorite: on));
    try {
      await _jf.setFavorite(_book.id, on);
    } on JellyfinException {
      if (mounted) setState(() => _book.setUserData(favorite: !on));
    }
  }

  Future<void> _read() async {
    if (_book.bookFormat != 'EPUB' && _book.bookFormat != 'PDF') {
      setState(() => _problem = 'Honu reads EPUB and PDF books.');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReaderPage(jellyfin: _jf, book: _book),
      ),
    );
    if (mounted) setState(() {}); // your new place, in the pod
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final book = _book;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final tint = blurHashColour(book.artBlurHash);
    final cover = book.cover;
    final place = HonuServices.maybeOf(context)?.settings.bookPlace(book.id);
    return Scaffold(
      body: Stack(
        children: [
          ListView(
            padding: EdgeInsets.only(bottom: 140 + bottom),
            children: [
              // As tall as a movie's art (420 under the status bar), the
              // cover (2:3) in its middle.
              ColoredBox(
                color: tint ?? c.surfaceGlass,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    0,
                    top + _coverRoom,
                    0,
                    _coverRoom,
                  ),
                  child: Center(
                    child: SizedBox(
                      width: _coverHeight * 2 / 3,
                      height: _coverHeight,
                      child: cover == null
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
                                item: book,
                                image: cover,
                                width: _coverHeight * 2 / 3,
                              ),
                            ),
                    ),
                  ),
                ),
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
                          ?book.bookFormat,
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
                      Text(
                        overview,
                        style: HonuPhoneText.body.copyWith(
                          height: 1.45,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          Positioned(
            left: 24,
            top: top + 8,
            child: PhoneIconButton(
              icon: HonuIcons.back,
              semanticLabel: 'Back',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: bottom > 0 ? bottom : 16,
            child: LayoutBuilder(
              builder: (context, box) => PhonePod(
                width: box.maxWidth,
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
                          child: Text(
                            place == null
                                ? ''
                                : HonuText.label(
                                    'Chapter ${place.chapter + 1} · '
                                    '${(place.done * 100).round()}%',
                                  ),
                            style: HonuText.labelStyle.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      PhoneDownloadButton(
                        jellyfin: widget.jellyfin,
                        items: [book],
                      ),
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

/// The cover's height, and the room above and below it, in a movie's
/// 420-tall art.
const _coverHeight = 328.0;
const _coverRoom = (420 - _coverHeight) / 2;
