// Settings (PRD ST-1..3, "deliberately small"; Figma "Soft · Settings" A):
// the side panel's look. Sections on the page on the left, their rows on a
// panel over it; a choice opens as a level in the panel, as on a detail
// page. About (Figma "Settings · About"): version, updates, what's new.
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/updates.dart';
import '../../core/session/settings.dart';
import '../../ui/focusable.dart';
import '../../ui/layout.dart';
import '../../ui/sheet.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../onboarding/services.dart';
import '../onboarding/server_address.dart';
import '../onboarding/welcome_page.dart';
import '../onboarding/whos_watching_page.dart';
import '../player/player_page.dart';
import '../social/social.dart';
import '../../ui/nav.dart';
import '../../ui/pod_lane.dart';
import '../../ui/pod_menu.dart';

enum _Section { profile, subtitles, device, about }

/// Languages offered for audio and subtitles (Jellyfin's 3-letter codes).
/// null = the file's own default.
const _languages = <String?, String>{
  null: 'File default',
  'eng': 'English',
  'spa': 'Spanish',
  'fra': 'French',
  'deu': 'German',
  'ita': 'Italian',
  'por': 'Portuguese',
  'nld': 'Dutch',
  'swe': 'Swedish',
  'nor': 'Norwegian',
  'dan': 'Danish',
  'fin': 'Finnish',
  'pol': 'Polish',
  'rus': 'Russian',
  'jpn': 'Japanese',
  'kor': 'Korean',
  'zho': 'Chinese',
  'hin': 'Hindi',
  'ara': 'Arabic',
};

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.jellyfin});
  final Jellyfin jellyfin;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Jellyfin get _jf => widget.jellyfin;
  _Section _section = _Section.profile;

  /// A level open in the panel (a list of choices): its title and rows, or
  /// a [text] to read (release notes).
  ({String title, List<PodMenuRow> Function() rows, String? text})? _level;

  /// The row that opened [_level]: focus returns to it.
  final _opener = FocusNode();
  String? _openedBy;

  @override
  void dispose() {
    _opener.dispose();
    super.dispose();
  }

  Map<String, dynamic>? _config; // the account's preferences
  ServerInfo? _server;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (config, server) = await (
        _jf.userConfiguration(),
        _jf.publicInfo(),
      ).wait;
      if (mounted) {
        setState(() {
          _config = config;
          _server = server;
        });
      }
    } on Object {
      // Shown as "—" until the server answers.
    }
  }

  static const _statuses = {
    HonuStatus.online: 'Online',
    HonuStatus.away: 'Away',
    HonuStatus.doNotDisturb: 'Do not disturb',
    HonuStatus.invisible: 'Invisible',
  };

  /// Ends this profile's sign-in on this device (and on the server). With
  /// [remove], the profile goes too; otherwise it stays on Who's watching,
  /// and picking it asks for the password again.
  Future<void> _signOut({bool remove = false}) async {
    final services = HonuServices.of(context);
    services.music?.stop();
    final profile = profileOf(context, _jf);
    try {
      await _jf.logout();
    } on JellyfinException {
      // Signed out here either way.
    }
    if (profile != null) {
      await (remove
          ? services.store.remove(profile)
          : services.store.signOut(profile));
    }
    _jf.close();
    if (!mounted) return;
    final anyLeft = services.store.profiles.isNotEmpty;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) =>
            anyLeft ? const WhosWatchingPage() : const WelcomePage(),
      ),
      (_) => false,
    );
  }

  String _language(String key) {
    final code = _config?[key] as String?;
    if (_config == null) return '—';
    return _languages[code == null || code.isEmpty ? null : code] ??
        code!.toUpperCase();
  }

  String get _sectionName => switch (_section) {
    _Section.profile => 'Profile',
    _Section.subtitles => 'Subtitles',
    _Section.device => 'Device',
    _Section.about => 'About',
  };

  /// Opens a list of choices as a level in the panel; picking one sets it
  /// and comes back.
  void _choose<T>(
    String title,
    Map<T, String> options,
    T current,
    ValueChanged<T> onPick,
  ) {
    _openedBy = title;
    setState(
      () => _level = (
        title: title,
        text: null,
        rows: () => [
          for (final e in options.entries)
            PodMenuRow(
              label: e.value,
              checked: e.key == current,
              start: e.key == current,
              onSelect: () {
                onPick(e.key);
                _closeLevel();
              },
            ),
        ],
      ),
    );
  }

  /// The notes of the update waiting to apply, else of this version.
  Future<void> _whatsNew() async {
    final ready = updateReady.value;
    final version = ready?.version ?? honuVersion;
    final notes = ready != null && ready.notes.isNotEmpty
        ? ready.notes
        : await releaseNotes(version);
    if (!mounted) return;
    _openedBy = "What's new";
    setState(
      () => _level = (
        title: "What's new in $version",
        text: notes ?? 'No notes for this version.',
        rows: () => [],
      ),
    );
  }

  void _closeLevel() {
    if (_level == null) return;
    setState(() => _level = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _opener.context != null) _opener.requestFocus();
    });
  }

  /// A row of the section; [opens] when it leads to a level of choices.
  PodMenuRow _row(
    String label, {
    String value = '',
    String? heading,
    bool opens = false,
    required VoidCallback onSelect,
  }) => PodMenuRow(
    heading: heading,
    label: label,
    value: value,
    more: opens,
    focusNode: label == _openedBy ? _opener : null,
    onSelect: onSelect,
  );

  Future<void> _setLanguage(String key, String? code) async {
    final config = _config;
    if (config == null) return;
    final updated = {...config, key: code ?? ''};
    setState(() => _config = updated);
    try {
      await _jf.saveUserConfiguration(updated);
    } on JellyfinException {
      if (mounted) setState(() => _config = config);
    }
  }

  void _chooseLanguage(String key, String title) {
    final code = _config?[key] as String?;
    if (_config == null) return;
    _choose<String?>(
      title,
      _languages,
      code == null || code.isEmpty ? null : code,
      (v) => _setLanguage(key, v),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final settings = HonuServices.of(context).settings;
    final level = _level;
    // No mini player over Settings.
    return PodPage(
      lane: HonuServices.of(context).lane,
      mode: LaneMode.hidden,
      // Back with a level open goes back a level.
      child: PopScope(
        canPop: level == null,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _closeLevel();
        },
        child: Scaffold(
          body: Stack(
            children: [
              // The page behind the panel, a shade lighter.
              Positioned.fill(child: ColoredBox(color: c.surfaceSubtle)),
              // Left: the heading (back), then the sections.
              Positioned(
                left: backLeft,
                top: 96,
                width: _panelLeft - backLeft - 40,
                bottom: 54,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PanelHeading(
                      eyebrow: _jf.userName ?? 'Honu',
                      title: 'Settings',
                      onBack: () => Navigator.of(context).maybePop(),
                    ),
                    // The panel's heading and rows sit level with these.
                    const SizedBox(height: 24),
                    for (final s in _Section.values)
                      _SectionRow(
                        label: switch (s) {
                          _Section.profile => 'Profile',
                          _Section.subtitles => 'Subtitles',
                          _Section.device => 'Device',
                          _Section.about => 'About',
                        },
                        selected: s == _section,
                        autofocus: s == _Section.profile,
                        onFocus: () {
                          if (s == _section) return;
                          setState(() {
                            _section = s;
                            _level = null;
                          });
                        },
                      ),
                  ],
                ),
              ),
              // Right: the panel, as a detail page's slides over its art.
              Positioned(
                left: _panelLeft,
                top: 0,
                right: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.ground,
                    boxShadow: const [
                      BoxShadow(color: Color(0x40000000), blurRadius: 48),
                    ],
                  ),
                  child: onSurface(
                    SheetSurface.panel,
                    ListenableBuilder(
                      listenable: Listenable.merge([
                        settings,
                        ?Social.current,
                        updateStatus,
                      ]),
                      builder: (context, _) => SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(72, 96, 72, 54),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          layoutBuilder: (current, previous) => Stack(
                            alignment: Alignment.topLeft,
                            children: [...previous, ?current],
                          ),
                          child: level == null
                              ? Column(
                                  key: ValueKey(_section),
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    PanelHeading(
                                      eyebrow: 'Settings',
                                      title: _sectionName,
                                      onBack: () => FocusManager
                                          .instance
                                          .primaryFocus
                                          ?.focusInDirection(
                                            TraversalDirection.left,
                                          ),
                                    ),
                                    const SizedBox(height: 24),
                                    ..._rows(context, settings),
                                  ],
                                )
                              : Column(
                                  key: ValueKey(level.title),
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    PodMenuPanel(
                                      eyebrow: _sectionName,
                                      title: level.title,
                                      onBack: _closeLevel,
                                      onDownFromLast: () {},
                                      rows: level.rows(),
                                    ),
                                    if (level.text case final text?)
                                      Text(
                                        text,
                                        style: HonuText.body.copyWith(
                                          color: c.textPrimary,
                                        ),
                                      ),
                                  ],
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const _panelLeft = 640.0;

  String _onOff(bool v) => v ? 'On' : 'Off';

  List<Widget> _rows(BuildContext context, HonuSettings settings) {
    final style = settings.subtitleStyle;
    return switch (_section) {
      _Section.profile => [
        _row(
          'Audio language',
          value: _language('AudioLanguagePreference'),
          opens: true,
          onSelect: () =>
              _chooseLanguage('AudioLanguagePreference', 'Audio language'),
        ),
        _row(
          'Subtitle language',
          value: _language('SubtitleLanguagePreference'),
          opens: true,
          onSelect: () => _chooseLanguage(
            'SubtitleLanguagePreference',
            'Subtitle language',
          ),
        ),
        // Honu Social: your status (also in your pod on Home), kept by the
        // server for this profile.
        if (Social.current case final social? when social.available)
          _row(
            'Your status',
            value: _statuses[social.mine]!,
            opens: true,
            onSelect: () => _choose(
              'Your status',
              _statuses,
              social.mine,
              social.setStatus,
            ),
          ),
        _row(
          'Switch profile',
          heading: 'Account',
          onSelect: () {
            HonuServices.of(context).music?.stop();
            Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(builder: (_) => const WhosWatchingPage()),
              (_) => false,
            );
          },
        ),
        _row('Sign out', onSelect: _signOut),
        _row(
          'Remove profile from this device',
          onSelect: () => _signOut(remove: true),
        ),
      ],
      // How Honu draws text subtitles (ASS/SSA keep their own look; image
      // subtitles are pictures).
      _Section.subtitles => [
        _row(
          'Size',
          value: style.size.label,
          opens: true,
          onSelect: () => _choose(
            'Size',
            {for (final v in SubtitleSize.values) v: v.label},
            style.size,
            (v) => settings.subtitleSize = v,
          ),
        ),
        _row(
          'Colour',
          value: style.colour.label,
          opens: true,
          onSelect: () => _choose(
            'Colour',
            {for (final v in SubtitleColour.values) v: v.label},
            style.colour,
            (v) => settings.subtitleColour = v,
          ),
        ),
        _row(
          'Background',
          value: style.background.label,
          opens: true,
          onSelect: () => _choose(
            'Background',
            {for (final v in SubtitleBackground.values) v: v.label},
            style.background,
            (v) => settings.subtitleBackground = v,
          ),
        ),
        _row(
          'Position',
          value: style.position.label,
          opens: true,
          onSelect: () => _choose(
            'Position',
            {for (final v in SubtitlePosition.values) v: v.label},
            style.position,
            (v) => settings.subtitlePosition = v,
          ),
        ),
      ],
      _Section.device => [
        // The same cap as the player's Quality, for this server on this
        // device.
        _row(
          'Quality limit',
          value: videoQualities[settings.maxBitrate(_jf.baseUrl)] ?? '',
          opens: true,
          onSelect: () => _choose(
            'Quality limit',
            videoQualities,
            settings.maxBitrate(_jf.baseUrl),
            (v) => settings.setMaxBitrate(_jf.baseUrl, v),
          ),
        ),
        _row(
          'Layout',
          value: settings.layout == LayoutChoice.auto
              ? 'Auto (${desktopLayout ? 'desktop' : 'TV'})'
              : settings.layout.label,
          opens: true,
          onSelect: () => _choose(
            'Layout · after restart',
            {for (final v in LayoutChoice.values) v: v.label},
            settings.layout,
            (v) => settings.layout = v,
          ),
        ),
        _row(
          'Convert HDR on the server',
          value: _onOff(settings.hdrOnServer),
          onSelect: () => settings.hdrOnServer = !settings.hdrOnServer,
        ),
        if (Platform.isLinux) // it only changes anything there
          _row(
            'Hardware decoding',
            value: '${_onOff(settings.hardwareDecoding)} · after restart',
            onSelect: () =>
                settings.hardwareDecoding = !settings.hardwareDecoding,
          ),
      ],
      _Section.about => [
        // No heading on the first rows, so they sit level with the sections
        // on the left (Privacy beside About).
        _row('Version', value: honuVersion, onSelect: () {}),
        _row(
          'Updates',
          value: switch (updateStatus.value) {
            UpdateStatus.checking => 'Checking…',
            UpdateStatus.upToDate => 'Up to date',
            UpdateStatus.ready =>
              '${updateReady.value!.version} ready · Restart',
            UpdateStatus.failed => "Couldn't check",
            UpdateStatus.notInstalled => 'Not installed',
          },
          opens: updateStatus.value != UpdateStatus.notInstalled,
          // Ready: restart into it; otherwise look again.
          onSelect: () => updateStatus.value == UpdateStatus.ready
              ? restartToUpdate()
              : checkForUpdate(again: true),
        ),
        _row("What's new", opens: true, onSelect: _whatsNew),
        _row('Privacy', value: 'No analytics', onSelect: () {}),
        _row(
          'Open-source licences',
          opens: true,
          onSelect: () => showLicensePage(
            context: context,
            applicationName: 'Honu',
            applicationVersion: honuVersion,
          ),
        ),
        _row(
          'Server',
          heading: 'Server',
          value: _server == null
              ? '—'
              : '${_server!.name} · Jellyfin '
                    '${_server!.version.split('.').take(2).join('.')}',
          // Several addresses (home, Tailscale): pick which one this
          // profile uses.
          onSelect: () => switchAddress(context, _jf),
        ),
        _row(
          'Honu Social',
          value: Social.current?.available ?? false
              ? 'Installed'
              : 'Not on this server',
          onSelect: () {},
        ),
      ],
    };
  }
}

/// A section on the left (the panel's square rows): focusing it shows the
/// section; the shown one keeps a faint fill while focus is in its rows.
class _SectionRow extends StatelessWidget {
  const _SectionRow({
    required this.label,
    required this.selected,
    required this.onFocus,
    this.autofocus = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onFocus;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (v) => v ? onFocus() : null,
      child: RowBleed(
        by: 24,
        child: HonuFocusable(
          autofocus: autofocus,
          onSelect: onFocus,
          builder: (context, focused) => Container(
            height: 72,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            alignment: Alignment.centerLeft,
            color: focused
                ? c.focusFill
                : selected
                ? c.surfaceSubtle
                : null,
            child: Text(
              label,
              style: HonuText.body.copyWith(
                color: focused
                    ? c.focusOn
                    : selected
                    ? c.textPrimary
                    : c.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
