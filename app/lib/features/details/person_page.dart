// A person (Figma 07c), opened from a title's Cast: portrait, name and
// biography, then the films and series they're in on this server.
import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../ui/nav.dart';
import '../../ui/blurhash.dart';
import '../../ui/controls.dart';
import '../../ui/fitted_title.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/media.dart';
import '../../ui/pod_lane.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../onboarding/services.dart';
import '../playback/item_menu.dart';
import 'details_page.dart';

class PersonPage extends StatefulWidget {
  const PersonPage({
    super.key,
    required this.jellyfin,
    required this.id,
    required this.name,
    this.imageTag,
  });

  final Jellyfin jellyfin;
  final String id;

  /// From the cast list, so the page has a name and face at once.
  final String name;
  final String? imageTag;

  @override
  State<PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends State<PersonPage> {
  Jellyfin get _jf => widget.jellyfin;
  MediaItem? _person;
  List<MediaItem>? _titles;

  @override
  void initState() {
    super.initState();
    _load();
    refreshPages.addListener(_load); // Cmd+R
  }

  @override
  void dispose() {
    refreshPages.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([
        _jf.item(widget.id),
        _jf.personItems(widget.id),
      ]);
      if (!mounted) return;
      setState(() {
        _person = r[0] as MediaItem;
        _titles = r[1] as List<MediaItem>;
      });
    } on JellyfinException {
      if (mounted) setState(() => _titles = const []);
    }
  }

  void _open(MediaItem item) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => DetailsPage(jellyfin: _jf, item: item),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final titles = _titles;
    final tag = widget.imageTag;
    return PodPage(
      lane: HonuServices.maybeOf(context)?.lane,
      // No mini player over a person's page.
      mode: LaneMode.hidden,
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: backLeft,
              top: 60,
              child: HonuIconButton(
                icon: HonuIcons.back,
                semanticLabel: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
            Positioned(
              left: 96,
              top: 160,
              width: 300,
              height: 400,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.surfaceGlass,
                  boxShadow: HonuEffects.lift(c),
                ),
                child: tag == null
                    ? ProfileTone(name: widget.name)
                    : Image.network(
                        _jf.personImageUrl(widget.id, tag, maxWidth: 600),
                        headers: _jf.headers,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            ProfileTone(name: widget.name),
                      ),
              ),
            ),
            Positioned(
              left: 456,
              top: 200,
              width: 980,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    HonuText.label(
                      titles == null
                          ? 'Actor'
                          : 'Actor  ·  ${titles.length} '
                                'title${titles.length == 1 ? '' : 's'}',
                    ),
                    style: HonuText.labelStyle.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: 18),
                  FittedTitle(widget.name, color: c.textPrimary),
                  const SizedBox(height: 18),
                  if (_person?.overview case final bio?)
                    Text(
                      bio,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: HonuText.body.copyWith(color: c.textSecondary),
                    ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 620,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 20,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 96),
                    child: Text(
                      HonuText.label('Appears in'),
                      style: HonuText.labelStyle.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 96,
                      vertical: 6,
                    ),
                    clipBehavior: Clip.none,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 36,
                      children: [
                        for (final (i, t) in (titles ?? const []).indexed)
                          ItemMenu(
                            jellyfin: _jf,
                            item: t,
                            onOpen: _open,
                            child: HonuPoster(
                              width: 200,
                              autofocus: i == 0,
                              title: t.title,
                              subtitle: t.years,
                              art: t.poster == null
                                  ? ColoredBox(color: c.surfaceGlass)
                                  : HonuImage(
                                      url: _jf.imageUrl(
                                        t.poster!,
                                        maxWidth: 400,
                                      ),
                                      headers: _jf.headers,
                                      width: 400,
                                      blurHash: t.blurHash(t.poster),
                                    ),
                              onSelect: () => _open(t),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
