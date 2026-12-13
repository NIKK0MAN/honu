// A cast member on a phone (the desktop's person page, Figma 07c): their
// photo across the top as a film's art is, their name, "Actor · 12 titles"
// and biography, then the films and series they're in, three across.
import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/jellyfin_client.dart';
import '../ui/blurhash.dart';
import '../ui/nav.dart' show ProfileTone;
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_details.dart';
import 'phone_menu.dart';
import 'phone_ui.dart';

typedef CastMember = ({String id, String name, String? role, String? imageTag});

void openPhonePerson(BuildContext context, Jellyfin jf, CastMember person) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhonePerson(jellyfin: jf, person: person),
      ),
    );

class PhonePerson extends StatefulWidget {
  const PhonePerson({super.key, required this.jellyfin, required this.person});
  final Jellyfin jellyfin;
  final CastMember person;

  @override
  State<PhonePerson> createState() => _PhonePersonState();
}

class _PhonePersonState extends State<PhonePerson> {
  Jellyfin get _jf => widget.jellyfin;
  String? _bio;
  List<MediaItem>? _titles;
  bool _more = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.person.id;
    try {
      final (person, titles) = await (_jf.item(id), _jf.personItems(id)).wait;
      if (mounted) {
        setState(() {
          _bio = person.overview;
          _titles = titles;
        });
      }
    } on Object {
      if (mounted) setState(() => _titles = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final p = widget.person;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final titles = _titles ?? const <MediaItem>[];
    final count = _titles == null
        ? null
        : '${titles.length} title${titles.length == 1 ? '' : 's'}';
    return Scaffold(
      body: Stack(
        children: [
          CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                // As tall as a film's art, the face kept in view.
                child: PhoneArtTap(
                  child: SizedBox(
                    height: 420 + top,
                    child: p.imageTag == null
                        ? ProfileTone(name: p.name)
                        : HonuImage(
                            url: _jf.personImageUrl(
                              p.id,
                              p.imageTag!,
                              maxWidth: 1200,
                            ),
                            headers: _jf.headers,
                            width: 1200,
                            alignment: const Alignment(0, -0.6),
                          ),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      Text(
                        p.name,
                        style: HonuPhoneText.title.copyWith(
                          color: c.textPrimary,
                        ),
                      ),
                      Text(
                        HonuText.label(['Actor', ?count].join(' · ')),
                        style: HonuPhoneText.meta.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                      if (_bio case final bio? when bio.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        GestureDetector(
                          onTap: () => setState(() => _more = !_more),
                          child: Text(
                            bio,
                            maxLines: _more ? null : 4,
                            overflow: _more ? null : TextOverflow.ellipsis,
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
              ),
              if (titles.isNotEmpty) ...[
                const SliverToBoxAdapter(child: PhoneHeading('Appears in')),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(24, 0, 24, 40 + bottom),
                  sliver: SliverLayoutBuilder(
                    builder: (context, box) {
                      const gap = 12.0;
                      final w = (box.crossAxisExtent - 2 * gap) / 3;
                      return SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: gap,
                          mainAxisSpacing: 20,
                          mainAxisExtent: w * 1.5 + 52,
                        ),
                        itemCount: titles.length,
                        itemBuilder: (context, i) => _tile(titles[i], w),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
          const PhoneBackButton(),
        ],
      ),
    );
  }

  /// As the library grid's: poster, title, year.
  Widget _tile(MediaItem item, double w) {
    final c = context.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => openPhoneItem(context, _jf, item),
      onLongPress: () => showPhoneHoldMenu(context, _jf, item),
      child: Column(
        spacing: 2,
        children: [
          SizedBox(
            width: w,
            height: w * 1.5,
            child: PhoneArt(
              jellyfin: _jf,
              item: item,
              image: item.poster,
              width: w,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: HonuPhoneText.body.copyWith(
              fontSize: 13,
              color: c.textPrimary,
            ),
          ),
          if (item.years case final years?)
            Text(
              years,
              maxLines: 1,
              textAlign: TextAlign.center,
              style: HonuPhoneText.label.copyWith(
                letterSpacing: 0,
                color: c.textTertiary,
              ),
            ),
        ],
      ),
    );
  }
}
