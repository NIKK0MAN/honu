// Who's watching? (Figma 03): the profiles signed in on this device as
// 220 px circles, plus Add profile. Picking a profile opens it; if its token
// is gone, it goes back through sign-in for that server.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'server_address.dart';
import '../../app.dart' show startPage;
import '../../core/session/profiles.dart';
import '../../ui/controls.dart';
import '../../ui/focusable.dart';
import '../../ui/icons.dart';
import '../../ui/nav.dart';
import '../../ui/plastic.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import '../../ui/user_face.dart';
import 'services.dart';

class WhosWatchingPage extends StatefulWidget {
  const WhosWatchingPage({super.key});

  @override
  State<WhosWatchingPage> createState() => _WhosWatchingPageState();
}

class _WhosWatchingPageState extends State<WhosWatchingPage> {
  // The first circle takes focus as the page opens (asking only by
  // autofocus, it could be left with nothing focused: no highlight).
  final _first = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _first.requestFocus();
      // Names and pictures changed on the server since they were saved.
      HonuServices.of(context).store.refreshAll(
        onEach: () {
          if (mounted) setState(() {});
        },
      );
    });
  }

  @override
  void dispose() {
    _first.dispose();
    super.dispose();
  }

  bool _opening = false;
  String? _slow; // whose server takes a while to answer

  Future<void> _open(BuildContext context, Profile p) async {
    // A second press while it opens would open Home twice.
    if (_opening) return;
    _opening = true;
    final slow = Timer(const Duration(milliseconds: 400), () {
      if (mounted) setState(() => _slow = p.key);
    });
    final services = HonuServices.of(context);
    try {
      final jf = await services.store.open(p);
      if (!context.mounted) return;
      if (jf != null) return services.goHome(context, jf);
      // Token missing (e.g. a new keyring): sign in again on that server.
      await signInAgain(context, p);
    } finally {
      slow.cancel();
      _opening = false;
      if (mounted) setState(() => _slow = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final services = HonuServices.of(context);
    // The profile used last comes first (and is focused).
    final recent = services.settings.recentUsers;
    int rank(String id) {
      final i = recent.indexOf(id);
      return i < 0 ? recent.length : i;
    }

    final profiles = [...services.store.profiles]
      ..sort((a, b) => rank(a.userId).compareTo(rank(b.userId)));
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 90,
          children: [
            Text(
              'Who’s watching?',
              style: HonuText.title.copyWith(color: c.textPrimary),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 80,
              children: [
                for (final (i, p) in profiles.indexed)
                  _ProfileCircle(
                    name: p.userName,
                    connecting: _slow == p.key,
                    // Profiles on more than one server: which is
                    // whose.
                    server:
                        {for (final q in profiles) q.serverId ?? q.serverUrl}
                                .length >
                            1
                        ? p.serverName
                        : null,
                    picture: p.picture(440, at: services.store.answered[p.key]),
                    autofocus: i == 0,
                    focusNode: i == 0 ? _first : null,
                    onSelect: () => _open(context, p),
                  ),
                _ProfileCircle(
                  name: 'Add',
                  add: true,
                  autofocus: profiles.isEmpty,
                  focusNode: profiles.isEmpty ? _first : null,
                  onSelect: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => startPage(signedOut: true),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileCircle extends StatelessWidget {
  const _ProfileCircle({
    required this.name,
    required this.onSelect,
    this.picture,
    this.add = false,
    this.autofocus = false,
    this.focusNode,
    this.server,
    this.connecting = false,
  });

  final String name;

  /// The profile's server, shown under the name when there are several.
  final String? server;
  final bool connecting;
  final VoidCallback onSelect;
  final String? picture;
  final bool add;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tone = ProfileTone.colors(name);
    return HonuFocusable(
      onSelect: onSelect,
      autofocus: autofocus,
      focusNode: focusNode,
      semanticLabel: server == null ? name : '$name, $server',
      builder: (context, focused) => SizedBox(
        width: 220,
        child: Column(
          spacing: 24,
          children: [
            // A profile sits in soft plastic, outlined cream when focused;
            // Add is the plastic alone, cream when focused.
            SizedBox.square(
              dimension: 220,
              child: add
                  ? PlasticControl(
                      focused: focused,
                      child: Center(
                        child: HonuIcon(
                          HonuIcons.plus,
                          size: 40,
                          color: focused ? c.focusOn : c.textSecondary,
                        ),
                      ),
                    )
                  : PlasticPill.soft(
                      base: c.surfaceFloat,
                      blur: false,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: DecoratedBox(
                          position: DecorationPosition.foreground,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: focused
                                ? Border.all(color: c.focusFill, width: 4)
                                : null,
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: tone,
                              ),
                            ),
                            child: picture == null
                                ? const SizedBox.expand()
                                : ClipOval(
                                    child: SizedBox.expand(
                                      child: UserFace(
                                        url: picture!,
                                        name: name,
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
            ),
            Column(
              spacing: 6,
              children: [
                Text(
                  connecting ? 'Connecting…' : name,
                  style: (focused ? HonuText.button : HonuText.body).copyWith(
                    color: focused ? c.textPrimary : c.textSecondary,
                  ),
                ),
                if (server case final s?)
                  Text(
                    HonuText.label(s),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HonuText.labelStyle.copyWith(color: c.textTertiary),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
