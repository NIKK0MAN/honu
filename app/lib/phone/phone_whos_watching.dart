// Who's watching on a phone (Figma M16): the profiles signed in on this
// phone, two to a row, then Add profile. A profile whose sign-in is gone
// goes back through sign-in on its server.
import 'package:material_ui/material_ui.dart';

import '../core/session/profiles.dart';
import '../features/onboarding/services.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import '../ui/user_face.dart';
import 'phone_sign_in.dart';
import 'phone_ui.dart';

/// The phone at launch: straight into the last profile's Home (you go
/// to Who's watching from Settings' Switch profile); Who's watching when
/// that profile is gone or its sign-in has run out.
class PhoneResumePage extends StatefulWidget {
  const PhoneResumePage({super.key});

  @override
  State<PhoneResumePage> createState() => _PhoneResumePageState();
}

class _PhoneResumePageState extends State<PhoneResumePage> {
  bool _choose = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _resume());
  }

  Future<void> _resume() async {
    final services = HonuServices.of(context);
    final last = services.settings.activeUser;
    final p = services.store.profiles
        .where((p) => p.userId == last)
        .firstOrNull;
    final jf = p == null ? null : await services.store.open(p);
    if (!mounted) return;
    if (jf == null) return setState(() => _choose = true);
    services.goHome(context, jf);
  }

  @override
  Widget build(BuildContext context) => _choose
      ? const PhoneWhosWatchingPage()
      // Opening the last profile: the equaliser, as Home shows it after.
      : const Scaffold(body: Center(child: PhoneLoading()));
}

class PhoneWhosWatchingPage extends StatefulWidget {
  const PhoneWhosWatchingPage({super.key});

  @override
  State<PhoneWhosWatchingPage> createState() => _PhoneWhosWatchingPageState();
}

class _PhoneWhosWatchingPageState extends State<PhoneWhosWatchingPage> {
  @override
  void initState() {
    super.initState();
    // Names and pictures changed on the server since they were saved.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => HonuServices.of(context).store.refreshAll(
        onEach: () {
          if (mounted) setState(() {});
        },
      ),
    );
  }

  bool _opening = false;

  Future<void> _open(BuildContext context, Profile p) async {
    // A second press while it opens would open Home twice.
    if (_opening) return;
    _opening = true;
    final services = HonuServices.of(context);
    final jf = await services.store.open(p);
    if (!context.mounted) return;
    if (jf != null) return services.goHome(context, jf);
    // Token missing (e.g. a new keyring): sign in again on that server.
    final url = await services.store.firstReachable(p) ?? p.addresses.first;
    _opening = false;
    if (!context.mounted) return;
    await _signIn(context, address: url, username: p.userName);
  }

  Future<void> _signIn(
    BuildContext context, {
    String? address,
    String username = '',
  }) {
    signInTyped = (server: '', user: ''); // someone else's, left unfinished
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PhoneSignInPage(address: address, username: username),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final services = HonuServices.of(context);
    // The profile used last comes first.
    final recent = services.settings.recentUsers;
    int rank(String id) {
      final i = recent.indexOf(id);
      return i < 0 ? recent.length : i;
    }

    final profiles = [...services.store.profiles]
      ..sort((a, b) => rank(a.userId).compareTo(rank(b.userId)));
    // Profiles on more than one server: say whose is where.
    final servers = {for (final p in profiles) p.serverId ?? p.serverUrl};
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 72, 24, 32),
          children: [
            Text(
              'Who’s watching?',
              textAlign: TextAlign.center,
              style: HonuPhoneText.title.copyWith(color: c.textPrimary),
            ),
            const SizedBox(height: 56),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 28,
              children: [
                for (final p in profiles)
                  _Profile(
                    name: p.userName,
                    server: servers.length > 1 ? p.serverName : null,
                    picture: p.picture(248, at: services.store.answered[p.key]),
                    onTap: () => _open(context, p),
                  ),
                _Profile(name: 'Add profile', onTap: () => _signIn(context)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Profile extends StatelessWidget {
  const _Profile({
    required this.name,
    required this.onTap,
    this.picture,
    this.server,
  });

  final String name;
  final String? picture;
  final String? server;
  final VoidCallback onTap;

  bool get _add => picture == null;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return PhoneTap(
      look: PhoneLook.art,

      label: server == null ? name : '$name, $server',
      onTap: onTap,
      child: SizedBox(
        width: 146,
        child: Column(
          children: [
            PhoneArtRim(
              round: true,
              child: _add
                  ? PhonePlastic(
                      size: const Size.square(124),
                      blur: false,
                      child: HonuIcon(
                        HonuIcons.plus,
                        size: 30,
                        color: c.textSecondary,
                      ),
                    )
                  : SizedBox.square(
                      dimension: 124,
                      // Their tone while the picture loads, or without one.
                      child: ClipOval(
                        child: UserFace(url: picture!, name: name),
                      ),
                    ),
            ),
            const SizedBox(height: 12),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: (_add ? HonuPhoneText.body : HonuPhoneText.button)
                  .copyWith(color: _add ? c.textSecondary : c.textPrimary),
            ),
            if (server case final s?)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  HonuText.label(s),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: HonuPhoneText.label.copyWith(color: c.textSecondary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
