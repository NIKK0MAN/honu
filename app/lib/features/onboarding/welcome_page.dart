// Welcome (Figma 01): servers found on the network, or enter an address.
// Picking one checks it (reachable? Jellyfin 12+?) and goes to sign-in.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../phone/phone_sign_in.dart';
import '../../ui/layout.dart'
    show desktopLayout, layoutFollowsWindow, phoneLayout;
import '../../core/jellyfin/discovery.dart';
import '../../core/jellyfin/find_server.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../ui/controls.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../note.dart';
import 'server_problem_page.dart';
import 'services.dart';
import 'sign_in_page.dart';
import 'text_entry_page.dart';

class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key, this.discover = discoverServers});

  /// Injectable for tests.
  final Stream<DiscoveredServer> Function() discover;

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> {
  final _found = <ServerInfo>[];
  bool _looking = true;
  StreamSubscription<DiscoveredServer>? _sub;

  @override
  void initState() {
    super.initState();
    _now = this;
    _look();
  }

  void _look() {
    setState(() => _looking = true);
    _sub?.cancel();
    final store = HonuServices.of(context).store;
    // Servers used before on this device, at whichever address answers
    // (network discovery doesn't reach every server, e.g. in Docker).
    for (final server in store.servers) {
      // Its addresses in order (home first): the first that answers.
      () async {
        for (final url in server.addresses) {
          try {
            final info = await Jellyfin(
              url,
              deviceId: store.deviceId,
            ).publicInfo().timeout(const Duration(seconds: 3));
            if (mounted && !_found.any((f) => f.id == info.id)) {
              setState(() => _found.add(info));
            }
            return;
          } on Object {
            // Not this one: the next address.
          }
        }
      }();
    }
    _sub = widget.discover().listen(
      (s) async {
        // Ask each server for its version so the row can show it.
        try {
          final info = await Jellyfin(
            normalizeServerAddress(s.address).toString(),
            deviceId: store.deviceId,
          ).publicInfo();
          if (mounted && !_found.any((f) => f.id == info.id)) {
            setState(() => _found.add(info));
          }
        } on Object {
          // A server that doesn't answer its own info isn't worth listing.
        }
      },
      onDone: () {
        if (mounted) setState(() => _looking = false);
      },
    );
  }

  static _WelcomePageState? _now;

  @override
  void dispose() {
    if (_now == this) _now = null;
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _enterAddress([String initial = '']) async {
    final typed = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => phoneLayout
            ? PhoneSignInPage(address: initial.isEmpty ? null : initial)
            : TextEntryPage(
                title: 'Add a server',
                label: 'Address',
                action: 'Connect',
                initial: initial.isEmpty ? signInTyped.server : initial,
                onTyped: (v) {
                  if (layoutFollowsWindow) {
                    signInTyped = (server: v, user: signInTyped.user);
                  }
                },
                symbols: true,
              ),
      ),
    );
    // The window got narrow and wide again meanwhile: another page is here.
    final here = mounted ? this : _now;
    if (typed != null && here != null) await here._connect(typed);
  }

  /// What was typed, as the address Honu tried (or as it is).
  static String _shown(String typed) {
    try {
      return normalizeServerAddress(typed).toString();
    } on FormatException {
      return typed;
    }
  }

  Future<void> _connect(String address) async {
    signInTyped = (server: '', user: ''); // for this server from here
    final services = HonuServices.of(context);
    final ({Jellyfin jf, ServerInfo info}) found;
    try {
      found = await findServer(address, deviceId: services.store.deviceId);
    } on JellyfinException catch (e) {
      if (!mounted) return;
      final choice = await Navigator.of(context).push<ServerProblemChoice>(
        MaterialPageRoute(
          builder: (_) => phoneLayout
              ? PhoneSignInPage(address: address)
              : ServerProblemPage.unreachable(
                  address: _shown(address),
                  badCertificate: e.badCertificate,
                ),
        ),
      );
      if (choice == ServerProblemChoice.retry) return _connect(address);
      if (choice == ServerProblemChoice.edit) {
        return _enterAddress(address);
      }
      return;
    }
    if (!mounted) return;
    final (:jf, :info) = found;
    if (!info.supported) {
      await Navigator.of(context).push<ServerProblemChoice>(
        MaterialPageRoute(
          builder: (_) => phoneLayout
              ? PhoneSignInPage(address: jf.baseUrl)
              : ServerProblemPage.tooOld(info: info),
        ),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => phoneLayout
            ? PhoneSignInPage(address: jf.baseUrl)
            : SignInPage(jellyfin: jf, server: info),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      body: Stack(
        children: [
          Center(
            child: SingleChildScrollView(
              padding: HonuSpace.safe,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    'assets/logo.png',
                    width: 132,
                    height: 132,
                    semanticLabel: 'Honu',
                  ),
                  const SizedBox(height: 28),
                  Text(
                    'Pick a server',
                    style: HonuText.title.copyWith(color: c.textPrimary),
                  ),
                  const SizedBox(height: 48),
                  for (final (i, s) in _found.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: _ServerRow(
                        server: s,
                        autofocus: i == 0,
                        onSelect: () => _connect(s.address),
                      ),
                    ),
                  const SizedBox(height: 28),
                  HonuButton(
                    label: 'Add address',
                    size: HonuButtonSize.small,
                    autofocus: _found.isEmpty,
                    onPressed: _enterAddress,
                  ),
                  if (_found.isEmpty) ...[
                    const SizedBox(height: 28),
                    SizedBox(
                      width: 760,
                      child: Text(
                        'Honu needs a Jellyfin server. Ask the person who runs '
                        'yours for its address.',
                        textAlign: TextAlign.center,
                        style: HonuText.body.copyWith(color: c.textSecondary),
                      ),
                    ),
                  ],
                  const SizedBox(height: 28),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 10,
                    children: [
                      if (_looking)
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: c.accentSage,
                          ),
                        ),
                      Text(
                        HonuText.label(
                          _looking
                              ? 'Searching'
                              : _found.isEmpty
                              ? 'No server found'
                              : '${_found.length} found',
                        ),
                        style: HonuText.labelStyle.copyWith(
                          color: c.textTertiary,
                        ),
                      ),
                    ],
                  ),
                  if (desktopLayout) ...[
                    const SizedBox(height: 28),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 12,
                      children: [
                        for (final (name, page) in const [
                          ('Help and contact', helpPage),
                          ('Privacy policy', privacyPage),
                        ])
                          HonuButton(
                            label: name,
                            size: HonuButtonSize.small,
                            onPressed: () => openHonuPage(context, page),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          // Opened from Who's watching (Add): a way back without a keyboard.
          if (Navigator.of(context).canPop())
            Padding(
              padding: HonuSpace.safe,
              child: HonuIconButton(
                icon: HonuIcons.back,
                semanticLabel: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
        ],
      ),
    );
  }
}

/// A found server: a plastic pill with its name and "address · Jellyfin
/// version"; focused, a cream face.
class _ServerRow extends StatelessWidget {
  const _ServerRow({
    required this.server,
    required this.onSelect,
    this.autofocus = false,
  });

  final ServerInfo server;
  final VoidCallback onSelect;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return HonuFocusable(
      onSelect: onSelect,
      autofocus: autofocus,
      semanticLabel: '${server.name}, ${server.summary}',
      builder: (context, focused) {
        final text = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 44, vertical: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(
                server.name,
                style: HonuText.button.copyWith(
                  color: focused ? c.focusOn : c.textPrimary,
                ),
              ),
              Text(
                HonuText.label(server.summary),
                style: HonuText.labelStyle.copyWith(
                  color: focused ? c.focusOn : c.textTertiary,
                ),
              ),
            ],
          ),
        );
        return SizedBox(
          width: 760,
          child: PlasticControl(
            focused: focused,
            radius: HonuRadius.pill,
            child: text,
          ),
        );
      },
    );
  }
}
