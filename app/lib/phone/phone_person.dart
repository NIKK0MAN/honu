// A cast member on a phone (the desktop's person page, Figma 07c): their
// photo across the top as a film's art is, their name, "Actor · 12 titles"
// and biography, then the films and series they're in, three across.
import 'package:material_ui/material_ui.dart';

import '../features/open_page.dart';
import '../features/details/person_page.dart' show personRoles, personTitles;
import '../ui/reload_on_save.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../ui/blurhash.dart';
import '../ui/nav.dart' show ProfileTone;
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_details.dart';
import 'phone_downloads.dart' show PhoneOffline;
import 'phone_menu.dart';
import 'phone_ui.dart';

typedef CastMember = ({String id, String name, String? role, String? imageTag});

void openPhonePerson(
  BuildContext context,
  Jellyfin jf,
  CastMember person, {
  String job = 'Actor',
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(builder: (_) => personPage(jf, person, job: job)),
);

class PhonePerson extends StatefulWidget {
  const PhonePerson({
    super.key,
    required this.jellyfin,
    required this.person,
    this.job = 'Actor',
  });
  final Jellyfin jellyfin;
  final CastMember person;

  /// What they did in the title it's opened from.
  final String job;

  @override
  State<PhonePerson> createState() => _PhonePersonState();
}

class _PhonePersonState extends State<PhonePerson> with ReloadOnSave {
  @override
  void reloadSaved() => _load();

  Jellyfin get _jf => widget.jellyfin;
  String? _bio;
  List<MediaItem>? _titles;

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool _failed = false;

  Future<void> _load() async {
    final id = widget.person.id;
    try {
      final (person, titles) = await (_jf.item(id), _jf.personItems(id)).wait;
      if (mounted) {
        setState(() {
          _bio = person.overview;
          _titles = titles;
          _failed = false;
        });
      }
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  Widget get _picture {
    final p = widget.person;
    return p.imageTag == null
        ? ProfileTone(name: p.name)
        : HonuImage(
            url: _jf.personImageUrl(
              p.id,
              p.imageTag!,
              maxWidth: phoneArtPixels,
            ),
            headers: _jf.headers,
            width: phoneArtPixels,
            alignment: const Alignment(0, -0.6),
          );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final p = widget.person;
    final top = MediaQuery.paddingOf(context).top;
    final titles = _titles ?? const <MediaItem>[];
    final count = _titles == null
        ? null
        : '${titles.length} title${titles.length == 1 ? '' : 's'}';
    final about = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(p.name, style: HonuPhoneText.title.copyWith(color: c.textPrimary)),
        Text(
          HonuText.label(
            [personRoles(p.id, _titles, widget.job), ?count].join(' · '),
          ),
          style: HonuPhoneText.meta.copyWith(color: c.textSecondary),
        ),
        if (_bio case final bio? when bio.isNotEmpty) ...[
          const SizedBox(height: 10),
          PhoneLongText(bio),
        ],
      ],
    );
    return Scaffold(
      body: Stack(
        children: [
          CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child:
                    // With room: a portrait beside it, as the desktop's.
                    phoneWide(context)
                    ? Padding(
                        padding: EdgeInsets.fromLTRB(
                          24,
                          top + phoneBackRoom,
                          24,
                          0,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 28,
                          children: [
                            SizedBox(width: 200, height: 267, child: _picture),
                            Expanded(child: about),
                          ],
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // As tall as a film's art, the face kept in view.
                          SizedBox(height: 420 + top, child: _picture),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                            child: about,
                          ),
                        ],
                      ),
              ),
              if (_failed)
                SliverToBoxAdapter(
                  child: PhoneOffline(
                    jellyfin: _jf,
                    text: 'The server didn’t answer.',
                    onRetry: _load,
                  ),
                ),
              if (titles.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: PhoneHeading(
                    personTitles(personRoles(p.id, _titles, widget.job)),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    24,
                    0,
                    24,
                    phoneBottomRoom(context, pod: false),
                  ),
                  sliver: SliverLayoutBuilder(
                    builder: (context, box) {
                      const gap = 12.0;
                      final n = phoneAcross(context);
                      final w = (box.crossAxisExtent - (n - 1) * gap) / n;
                      return SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: n,
                          crossAxisSpacing: gap,
                          mainAxisSpacing: 20,
                          mainAxisExtent:
                              w * 1.5 + textRoom(context, 52 + phoneTitleLine),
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
          const PhoneClockShade(),
        ],
      ),
    );
  }

  /// As the library grid's: poster, title, year.
  Widget _tile(MediaItem item, double w) {
    return PhoneTap(
      look: PhoneLook.art,

      label: spokenItem(item, item.years),
      onTap: () => openPhoneItem(context, _jf, item),
      onHold: () => showPhoneHoldMenu(context, _jf, item),
      child: PhonePoster(
        jellyfin: _jf,
        item: item,
        under: item.years,
        width: w,
      ),
    );
  }
}
