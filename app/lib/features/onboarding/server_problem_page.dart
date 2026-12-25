// "That server didn't answer" (01c) and "This server is too old" (01d):
// glass icon circle with the icon in the error colour, title, explanation,
// actions and the address as a label.
import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/find_server.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../ui/controls.dart';
import '../../ui/icons.dart';
import '../../ui/message.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';

/// What the user picked on the problem screen.
enum ServerProblemChoice { retry, edit, chooseAnother }

class ServerProblemPage extends StatelessWidget {
  const ServerProblemPage.unreachable({
    super.key,
    required this.address,
    this.badCertificate = false,
  }) : info = null;

  const ServerProblemPage.tooOld({super.key, required ServerInfo this.info})
    : address = '',
      badCertificate = false;

  final String address;
  final bool badCertificate;
  final ServerInfo? info;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final old = info;
    final host = old == null
        ? Uri.parse(address).authority
        : Uri.parse(old.address).authority;
    void choose(ServerProblemChoice v) => Navigator.of(context).pop(v);
    return Scaffold(
      body: Padding(
        padding: HonuSpace.safe,
        child: Stack(
          children: [
            HonuIconButton(
              icon: HonuIcons.back,
              semanticLabel: 'Back',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            HonuMessage(
              icon: old == null ? HonuIcons.server : HonuIcons.alert,
              iconColor: c.error,
              title: old == null ? 'Can’t reach $host' : 'Server too old',
              body: badCertificate
                  ? badCertificateText
                  : old == null
                  ? 'Check the address and that the server is on. If the '
                        'address starts with https://, type that too.'
                        '${Platform.isMacOS ? ' Also allow Honu in System Settings › Privacy & Security › Local Network.' : ''}'
                  : '${old.name} runs Jellyfin ${old.version}. Honu needs '
                        '$minimumJellyfinMajor or newer.',
              actions: old == null
                  ? [
                      HonuButton(
                        label: 'Try again',
                        autofocus: true,
                        onPressed: () => choose(ServerProblemChoice.retry),
                      ),
                      HonuButton(
                        label: 'Edit address',
                        onPressed: () => choose(ServerProblemChoice.edit),
                      ),
                    ]
                  : [
                      HonuButton(
                        label: 'Pick another',
                        autofocus: true,
                        onPressed: () =>
                            choose(ServerProblemChoice.chooseAnother),
                      ),
                    ],
              footnote: Text(
                HonuText.label(
                  old == null
                      ? 'Address · $host'
                      : '${old.name} · Jellyfin ${old.version}',
                ),
                style: HonuText.labelStyle.copyWith(color: c.textTertiary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
