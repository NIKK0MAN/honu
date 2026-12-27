// The tray behind ☰.
part of 'phone_shell.dart';

/// The ☰ menu (Figma M21c): the ☰ button grows into a plastic tray as the
/// hold menu's, down to the bottom of the screen; ✕ takes ☰'s place.
/// Search (the search bar, as elsewhere), the sections (yours raised),
/// Downloads, Settings, your profile and Switch profile.
class _NavTray extends StatefulWidget {
  const _NavTray({
    required this.from,
    required this.tint,
    required this.grow,
    required this.jellyfin,
    required this.tabs,
    required this.chosen,
    required this.onChoose,
    required this.onSearch,
    required this.onDownloads,
    required this.onSettings,
    required this.onProfile,
    required this.onSwitch,
    required this.musicMode,
    required this.onMusicMode,
  });
  final Rect from; // the ☰ button, on the screen
  final Color? tint; // the art's colour
  final Animation<double> grow;
  final Jellyfin jellyfin;
  final List<String> tabs;
  final int chosen;
  final ValueChanged<int> onChoose;
  final VoidCallback onSearch, onDownloads, onSettings;
  final VoidCallback onProfile, onSwitch;
  final bool musicMode;
  final VoidCallback onMusicMode;

  @override
  State<_NavTray> createState() => _NavTrayState();
}

class _NavTrayState extends State<_NavTray> {
  static const _icons = [
    HonuIcons.home,
    HonuIcons.film,
    HonuIcons.tv,
    HonuIcons.music,
    HonuIcons.book,
  ];
  static const _countKeys = [
    null,
    'MovieCount',
    'SeriesCount',
    'AlbumCount',
    'BookCount',
  ];
  Map<String, int> _counts = const {};
  final _field = TextEditingController();

  /// An iPad's tray is a card, only as tall as its rows: measured as they
  /// first show, while it's still the size of ☰.
  final _rows = GlobalKey();
  double? _rowsHeight;

  void _measure() {
    final h = _rows.currentContext?.size?.height;
    if (mounted && h != _rowsHeight) setState(() => _rowsHeight = h);
  }

  @override
  void initState() {
    super.initState();
    widget.jellyfin.itemCounts().then(
      (c) => mounted ? setState(() => _counts = c) : null,
      onError: (Object _) {}, // no counts: the rows without them
    );
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  // Lined up with ✕ (its icon centred in the ☰ button): every icon under
  // its icon, every word where the heading starts. The tray's list starts
  // as far in from the screen as the button.
  static const _iconAt = (phoneControl - 20) / 2; // from the list's edge
  static const _wordsAt = phoneControl + 12; // the heading, beside ✕
  static const _gap = _wordsAt - _iconAt - 20; // icon to words

  /// A row in from the tray's edges, its count as far in from the right as
  /// its icon from the left (the raised pill's edges).
  static Widget _inset(Widget row) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: _iconAt),
    child: row,
  );

  /// Closes the tray, then [then] (a page opens over the section).
  void _go(VoidCallback then) {
    Navigator.of(context).pop();
    then();
  }

  String? _count(int i) => switch (_countKeys[i]) {
    final key? => switch (_counts[key]) {
      final n? => _thousands(n),
      null => null,
    },
    null => null,
  };

  static String _thousands(int n) => n.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final size = MediaQuery.sizeOf(context);
    final from = widget.from;
    // Its ✕ where ☰ was: 4 from the screen's sides, 16 above the button.
    final wide = phoneWide(context);
    if (wide) WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final top = 16 + from.height + 12;
    final tray = Rect.fromLTRB(
      4,
      from.top - 16,
      wide ? 420 : size.width - 4,
      wide
          ? min(
              size.height - 16,
              from.top - 16 + top + (_rowsHeight ?? size.height) + 20,
            )
          : size.height,
    );
    final users = HonuServices.maybeOf(context)?.store;
    final me = users?.profiles
        .where((p) => p.userId == widget.jellyfin.userId)
        .firstOrNull;
    final saving = downloads.all.where((d) => !d.done).length;
    final menu = <Widget>[
      const PhoneMenuDivider(),
      const SizedBox(height: 8),
      // Search as it looks elsewhere: tapped, the search page opens.
      PhoneTap(
        label: 'Search',
        onTap: () => _go(widget.onSearch),
        child: AbsorbPointer(
          child: PhoneSearchBar(
            controller: _field,
            open: true,
            autofocus: false,
            closable: false,
            // The bar's face sits inset in its plastic.
            leading: _iconAt - (phoneControl - phoneControlFace) / 2,
            gap: _gap,
            onOpen: () {},
            onClose: () {},
          ),
        ),
      ),
      const SizedBox(height: 8),
      for (final (i, t) in widget.tabs.indexed)
        Stack(
          clipBehavior: Clip.none,
          children: [
            if (i == widget.chosen)
              Positioned(
                left: 0,
                right: 0,
                top: 4,
                bottom: 4,
                child: const PlasticFace(
                  focused: false,
                  chosen: true,
                  radius: HonuRadius.pill,
                  child: SizedBox.expand(),
                ),
              ),
            _inset(
              PhoneMenuRow(
                reach: _iconAt,
                gap: _gap,
                icon: _icons[i],
                label: t,
                value: _count(i),
                chosen: i == widget.chosen,
                onTap: () => _go(() => widget.onChoose(i)),
              ),
            ),
          ],
        ),
      // Music mode, in a group of its own: a switch, not a section.
      // Music's views as the bottom bar, the app opening there.
      const PhoneMenuDivider(),
      _inset(
        PhoneMenuRow(
          reach: _iconAt,
          gap: _gap,
          icon: HonuIcons.headphones,
          label: 'Music mode',
          on: widget.musicMode,
          trailing: phoneSwitch(context.colors, on: widget.musicMode),
          onTap: () => _go(widget.onMusicMode),
        ),
      ),
      const PhoneMenuDivider(),
      _inset(
        PhoneMenuRow(
          reach: _iconAt,
          gap: _gap,
          icon: HonuIcons.download,
          label: 'Downloads',
          value: [
            if (downloads.usedBytes > 0) byteSize(downloads.usedBytes),
            if (saving > 0) '$saving saving',
          ].join(' · '),
          onTap: () => _go(widget.onDownloads),
        ),
      ),
      _inset(
        PhoneMenuRow(
          reach: _iconAt,
          gap: _gap,
          icon: HonuIcons.settings,
          label: 'Settings',
          onTap: () => _go(widget.onSettings),
        ),
      ),
      const PhoneMenuDivider(),
      // Profiles come with Honu Social.
      if (Social.current?.available ?? false)
        _inset(
          PhoneMenuRow(
            reach: _iconAt,
            gap: _gap,
            icon: HonuIcons.user,
            label: 'Profile',
            onTap: () => _go(widget.onProfile),
          ),
        ),
      _inset(
        PhoneMenuRow(
          reach: _iconAt,
          gap: _gap,
          icon: HonuIcons.users,
          label: 'Switch profile',
          onTap: () => _go(widget.onSwitch),
        ),
      ),
    ];
    return AnimatedBuilder(
      animation: widget.grow,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(widget.grow.value);
        final shown = Rect.lerp(from, tray, t)!;
        // The words come in once the tray has mostly grown.
        final words = ((t - 0.55) / 0.45).clamp(0.0, 1.0);
        final corner = BorderRadius.lerp(
          BorderRadius.circular(from.height / 2),
          wide
              ? BorderRadius.circular(28)
              : const BorderRadius.vertical(top: Radius.circular(28)),
          t,
        )!;
        return Material(
          type: MaterialType.transparency,
          child: PlasticScope(
            child: Stack(
              children: [
                Positioned.fromRect(
                  rect: shown,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: corner,
                      boxShadow: const [phoneTrayShadow],
                    ),
                    child: ClipRRect(
                      borderRadius: corner,
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        minWidth: tray.width,
                        maxWidth: tray.width,
                        minHeight: tray.height,
                        maxHeight: tray.height,
                        child: Stack(
                          children: [
                            // Taller than a phone's tray, as a sheet's.
                            Positioned.fill(
                              bottom: wide ? 0 : -56,
                              child: PhoneTrayPlastic(tint: widget.tint),
                            ),
                            Opacity(
                              opacity: words,
                              child: SingleChildScrollView(
                                // In line with the ☰ button (the tray is 4 in).
                                padding: EdgeInsets.fromLTRB(
                                  from.left - 4,
                                  top,
                                  from.left - 4,
                                  wide
                                      ? 20
                                      : 24 +
                                            MediaQuery.paddingOf(context)
                                                .bottom,
                                ),
                                child: Column(
                                  key: _rows,
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: menu,
                                ),
                              ),
                            ),
                            // Beside ✕: whose Honu this is, as the hold menu's
                            // heading.
                            Positioned(
                              left: from.left - 4 + from.width + 12,
                              // Centred on ✕; a little taller than it.
                              top: 16 + from.height / 2,
                              child: FractionalTranslation(
                                translation: const Offset(0, -0.5),
                                child: Opacity(
                                  opacity: words,
                                  child: PhoneFixedText(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          HonuText.label('Honu'),
                                          style: HonuPhoneText.label.copyWith(
                                            color: c.textOnPlastic,
                                          ),
                                        ),
                                        if (me != null)
                                          Text(
                                            me.userName,
                                            style: HonuPhoneText.title.copyWith(
                                              fontSize: 24,
                                              color: c.textPrimary,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // ☰ turns into ✕, in its place.
                Positioned.fromRect(
                  rect: from,
                  child: PhoneIconButton(
                    icon: t < 0.5 ? HonuIcons.menu : HonuIcons.close,
                    semanticLabel: 'Close menu',
                    size: from.width,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
