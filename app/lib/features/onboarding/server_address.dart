// A server at more than one address: home and Tailscale. Honu
// picks by itself (home first); Settings' Server row lets you choose.
import 'package:material_ui/material_ui.dart';

import '../../app.dart' show startPage;
import '../../phone/phone_sign_in.dart';
import '../../phone/phone_sort_sheet.dart'
    show PhoneSheet, PhoneSheetRow, showPhoneSheet;
import '../../ui/layout.dart' show phoneLayout;
import '../../core/jellyfin/jellyfin_client.dart';
import '../../core/session/profiles.dart';
import '../../ui/sheet.dart';
import 'server_problem_page.dart';
import 'services.dart';
import 'sign_in_page.dart';

/// The profile [jf] belongs to (the same user on its server, at any of
/// its addresses).
Profile? profileOf(BuildContext context, Jellyfin jf) =>
    HonuServices.maybeOf(context)?.store.profiles
        .where((p) => p.userId == jf.userId && p.isServer(jf.baseUrl))
        .firstOrNull;

String _where(String url) => isHomeAddress(url) ? 'Home network' : 'Remote';

/// Picks one of [urls] for [profile]'s server ([now] in use); null when
/// dismissed.
Future<String?> pickAddress(
  BuildContext context,
  Profile profile,
  List<String> urls, {
  String? now,
}) {
  if (phoneLayout) {
    return showPhoneSheet<String>(
      context,
      (sheet) => PhoneSheet(
        eyebrow: profile.serverName,
        title: 'Which address?',
        children: [
          for (final url in urls)
            PhoneSheetRow(
              label: Uri.parse(url).host,
              value: _where(url),
              chosen: url == now,
              onTap: () => Navigator.of(sheet).pop(url),
            ),
        ],
      ),
    );
  }
  return showHonuSheet<String>(
    context,
    Builder(
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          HonuSheetHeader(eyebrow: profile.serverName, title: 'Which address?'),
          const SizedBox(height: 16),
          for (final (i, url) in urls.indexed)
            HonuSheetRow(
              label: Uri.parse(url).host,
              value: _where(url),
              chosen: url == now,
              trailing: SheetRadio(url == now),
              autofocus: i == 0,
              onSelect: () => Navigator.of(sheet).pop(url),
            ),
        ],
      ),
    ),
  );
}

/// The profile's sign-in ended (replaced, signed out) or is missing: sign
/// in again on its server, at the first address that answers (home first).
Future<void> signInAgain(BuildContext context, Profile profile) async {
  final services = HonuServices.of(context);
  final url =
      await services.store.firstReachable(profile) ?? profile.addresses.first;
  if (!context.mounted) return;
  final fresh = Jellyfin(url, deviceId: services.store.deviceId);
  try {
    final info = await fresh.publicInfo().timeout(
      const Duration(seconds: 5),
      onTimeout: () => throw JellyfinException(JellyfinError.unreachable),
    );
    if (!context.mounted) return;
    signInTyped = (server: '', user: ''); // someone else's, left unfinished
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => phoneLayout
            ? PhoneSignInPage(address: url, username: profile.userName)
            : SignInPage(
                jellyfin: fresh,
                server: info,
                username: profile.userName,
              ),
      ),
    );
  } on JellyfinException catch (e) {
    if (!context.mounted) return;
    final choice = await Navigator.of(context).push<ServerProblemChoice>(
      MaterialPageRoute(
        builder: (_) => ServerProblemPage.unreachable(
          address: url,
          badCertificate: e.badCertificate,
        ),
      ),
    );
    if (!context.mounted || choice == null) return;
    if (choice == ServerProblemChoice.retry) {
      return signInAgain(context, profile);
    }
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => startPage(signedOut: true)));
  }
}

/// Settings' Server row: switch the address this profile uses (it becomes
/// the preferred one) and reopen Home on it.
Future<void> switchAddress(BuildContext context, Jellyfin jf) async {
  final services = HonuServices.of(context);
  final profile = profileOf(context, jf);
  if (profile == null || profile.addresses.length < 2) return;
  final urls = await services.store.reachable(profile);
  if (!context.mounted || urls.length < 2) return;
  final url = await pickAddress(context, profile, urls, now: jf.baseUrl);
  if (url == null || url == jf.baseUrl || !context.mounted) return;
  services.store.prefer(profile, url);
  final opened = await services.store.open(profile, at: url);
  if (opened != null && context.mounted) services.goHome(context, opened);
}
