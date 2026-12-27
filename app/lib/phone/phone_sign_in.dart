// Sign in on a phone (Figma M15): the server, username and password on one
// page, typed with the phone's own keyboard; Sign in, then Quick Connect as
// the other way in. Phones can't count on finding servers on the network
// (iOS needs a special permission to look), so the address is typed, filled
// in with the last server used. The password is never stored.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/jellyfin/find_server.dart';
import '../core/jellyfin/jellyfin_client.dart';
import '../core/layout_mode.dart'
    show layoutFollowsWindow, layoutHeldBy, releaseLayout;
import '../core/log.dart';
import '../features/note.dart';
import '../features/onboarding/services.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'phone_ui.dart';
import '../ui/focusable.dart';

class PhoneSignInPage extends StatefulWidget {
  const PhoneSignInPage({super.key, this.address, this.username = ''});

  /// The server to fill in (signing in again); else the last one used.
  final String? address;
  final String username;

  @override
  State<PhoneSignInPage> createState() => _PhoneSignInPageState();
}

class _PhoneSignInPageState extends State<PhoneSignInPage> {
  late final _server = TextEditingController(
    text: _shortAddress(
      (signInTyped.server.isEmpty ? null : signInTyped.server) ??
          widget.address ??
          HonuServices.of(context)
              .store
              .servers
              .firstOrNull
              ?.addresses
              .firstOrNull ??
          '',
    ),
  );
  late final _user = TextEditingController(
    text: signInTyped.user.isEmpty ? widget.username : signInTyped.user,
  );
  final _pass = TextEditingController();
  final _userNode = FocusNode();
  final _passNode = FocusNode();

  bool _reveal = false;
  bool _busy = false;
  bool _wrongPassword = false;
  String? _problem;

  /// The server answering at the typed address, once checked.
  ({Jellyfin jf, ServerInfo info})? _found;
  String? _foundAt; // as typed

  /// Quick Connect's code while it waits for approval.
  String? _code;
  Timer? _poll;

  @override
  void dispose() {
    releaseLayout(this);
    _poll?.cancel();
    for (final c in [_server, _user, _pass]) {
      c.dispose();
    }
    _userNode.dispose();
    _passNode.dispose();
    super.dispose();
  }

  /// "http://home.lan:8096" shows as "home.lan:8096"; https stays spelled out.
  static String _shortAddress(String url) =>
      url.startsWith('http://') ? url.substring(7) : url;

  /// The server at the typed address: checked once per address.
  Future<({Jellyfin jf, ServerInfo info})?> _connect() async {
    final typed = _server.text.trim();
    if (_found case final f? when _foundAt == typed) return f;
    final store = HonuServices.of(context).store;
    log('[sign-in] checking $typed');
    try {
      final found = await findServer(typed, deviceId: store.deviceId);
      final info = found.info;
      if (!info.supported) {
        _say(
          '${info.name} runs Jellyfin ${info.version}. '
          'Honu needs $minimumJellyfinMajor or newer.',
        );
        return null;
      }
      _foundAt = typed;
      _found = found;
      // Said once, before anything is sent: signing in again goes ahead.
      if (isExposed(found.jf.baseUrl)) {
        _say('$exposedWarning Sign in again to continue.');
        return null;
      }
      return found;
    } on JellyfinException catch (e) {
      log('[sign-in] no server at $typed: $e');
      _say(
        e.badCertificate
            ? badCertificateText
            : 'Can’t reach a server at $typed.',
      );
      return null;
    }
  }

  void _typed() {
    if (layoutFollowsWindow) {
      signInTyped = (server: _server.text, user: _user.text);
    }
    setState(() => _problem = null);
  }

  void _say(String problem) {
    if (mounted) setState(() => _problem = problem);
  }

  Future<void> _signIn() async {
    if (_busy || _user.text.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    layoutHeldBy.value = this;
    setState(() {
      _busy = true;
      _problem = null;
      _wrongPassword = false;
    });
    try {
      final found = await _connect();
      if (found == null) return;
      try {
        await found.jf.signIn(_user.text.trim(), _pass.text);
        await _done(found);
      } on JellyfinException catch (e) {
        _wrongPassword = e.error == JellyfinError.unauthorized;
        _say(
          _wrongPassword
              ? 'Wrong password.'
              : 'Can’t reach ${found.info.name}.',
        );
      }
    } finally {
      if (_code == null) releaseLayout(this);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _quickConnect() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    layoutHeldBy.value = this;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final found = await _connect();
      if (found == null) return;
      final qc = await found.jf.startQuickConnect();
      if (!mounted) return;
      setState(() => _code = qc.code);
      var asking = false; // one at a time, however slow the server
      _poll = Timer.periodic(const Duration(seconds: 2), (poll) async {
        if (asking) return;
        asking = true;
        try {
          if (!await found.jf.quickConnectApproved(qc.secret)) return;
          if (!poll.isActive) return; // left, or signed in by password
          await found.jf.finishQuickConnect(qc.secret);
          poll.cancel();
          await _done(found);
        } on JellyfinException {
          // Keep waiting; a dropped request shouldn't end Quick Connect.
        } finally {
          asking = false;
        }
      });
    } on JellyfinException catch (e) {
      // Switched off, the server answers 401.
      _say(
        e.error == JellyfinError.unauthorized
            ? 'Quick Connect is switched off on this server.'
            : 'Couldn’t reach the server. Try again.',
      );
    } finally {
      if (_code == null) releaseLayout(this);
      if (mounted) setState(() => _busy = false);
    }
  }

  void _usePassword() {
    releaseLayout(this);
    _poll?.cancel();
    setState(() => _code = null);
  }

  Future<void> _done(({Jellyfin jf, ServerInfo info}) found) async {
    _poll?.cancel();
    if (!mounted) return;
    final services = HonuServices.of(context);
    await services.store.save(
      found.jf,
      serverName: found.info.name,
      serverId: found.info.id,
    );
    if (mounted) services.goHome(context, found.jf);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final code = _code;
    final canPop = Navigator.of(context).canPop();
    return PopScope(
      // Back on the Quick Connect code returns to the password.
      canPop: code == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _usePassword();
      },
      child: Scaffold(
        body: SafeArea(
          child: ListView(
            // As wide as on the largest phone, in an iPad's middle.
            padding: EdgeInsets.fromLTRB(
              phonePodSide(context),
              8,
              phonePodSide(context),
              32,
            ),
            children: [
              SizedBox(
                height: phoneControl,
                child: canPop || code != null
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: PhoneIconButton(
                          icon: HonuIcons.back,
                          semanticLabel: 'Back',
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      )
                    : null,
              ),
              const SizedBox(height: 24),
              Text(
                code == null ? 'Sign in' : 'Quick Connect',
                style: HonuPhoneText.title.copyWith(color: c.textPrimary),
              ),
              const SizedBox(height: 2),
              Text(
                _found?.info.name ?? 'Your Jellyfin server',
                style: HonuPhoneText.meta.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: 28),
              if (code == null) ..._form(c) else ..._waiting(c, code),
            ],
          ),
        ),
      ),
    );
  }

  Widget? get _problemText => _problem == null
      ? null
      : Padding(
          padding: const EdgeInsets.only(top: 16, left: 4),
          child: Semantics(
            liveRegion: true, // said as it appears
            child: Text(
              _problem!,
              style: HonuPhoneText.body.copyWith(color: context.colors.error),
            ),
          ),
        );

  List<Widget> _form(HonuColors c) => [
    const PhoneLabel('Server'),
    PhoneField(
      controller: _server,
      semanticLabel: 'Address',
      keyboardType: TextInputType.url,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.url],
      onChanged: (_) => _typed(),
      onSubmitted: (_) => _userNode.requestFocus(),
    ),
    const SizedBox(height: 16),
    const PhoneLabel('Username'),
    PhoneField(
      controller: _user,
      focusNode: _userNode,
      semanticLabel: 'Username',
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.username],
      onChanged: (_) => _typed(),
      onSubmitted: (_) => _passNode.requestFocus(),
    ),
    const SizedBox(height: 16),
    const PhoneLabel('Password'),
    PhoneField(
      controller: _pass,
      focusNode: _passNode,
      semanticLabel: 'Password',
      obscure: !_reveal,
      error: _wrongPassword,
      textInputAction: TextInputAction.go,
      autofillHints: const [AutofillHints.password],
      onChanged: (_) => setState(() {
        _problem = null;
        _wrongPassword = false;
      }),
      onSubmitted: (_) => _signIn(),
      trailing: TouchArea(
        reach: const EdgeInsets.symmetric(horizontal: 8),
        child: PhoneTap(
          label: _reveal ? 'Hide password' : 'Show password',
          onTap: () => setState(() => _reveal = !_reveal),
          child: SizedBox(
            height: phoneControl,
            child: Center(
              widthFactor: 1,
              child: Text(
                _reveal ? 'Hide' : 'Show',
                style: HonuPhoneText.body.copyWith(color: c.textSecondary),
              ),
            ),
          ),
        ),
      ),
    ),
    ?_problemText,
    const SizedBox(height: 32),
    PhoneButton(
      label: _busy ? 'Signing in…' : 'Sign in',
      lit: true,
      onPressed: _user.text.trim().isEmpty || _server.text.trim().isEmpty
          ? null
          : _signIn,
    ),
    const SizedBox(height: 12),
    PhoneButton(
      label: 'Use Quick Connect instead',
      onPressed: _server.text.trim().isEmpty ? null : _quickConnect,
    ),
    const SizedBox(height: 32),
    Text(
      'Honu plays the films, shows, music and books on your own Jellyfin '
      'server. No server? Ask the person who runs yours.',
      textAlign: TextAlign.center,
      style: HonuPhoneText.meta.copyWith(color: c.textSecondary),
    ),
    Wrap(
      alignment: WrapAlignment.center,
      spacing: 32,
      children: [
        for (final (name, page) in const [
          ('Help and contact', helpPage),
          ('Privacy policy', privacyPage),
        ])
          PhoneTap(
            label: name,
            onTap: () => openHonuPage(context, page),
            child: SizedBox(
              height: phoneControl,
              child: Center(
                widthFactor: 1,
                child: Text(
                  name,
                  style: HonuPhoneText.body.copyWith(color: c.textPrimary),
                ),
              ),
            ),
          ),
      ],
    ),
  ];

  List<Widget> _waiting(HonuColors c, String code) => [
    const SizedBox(height: 24),
    Center(
      child: Text(
        '${code.substring(0, 3)} ${code.substring(3)}',
        style: HonuPhoneText.label.copyWith(
          fontSize: 56,
          letterSpacing: 3,
          color: c.textPrimary,
        ),
      ),
    ),
    const SizedBox(height: 12),
    Text(
      'Enter this code on a signed-in device.',
      textAlign: TextAlign.center,
      style: HonuPhoneText.body.copyWith(color: c.textSecondary),
    ),
    const SizedBox(height: 14),
    Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 8,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: c.accentSage,
          ),
        ),
        Text(
          HonuText.label('Waiting'),
          style: HonuPhoneText.label.copyWith(color: c.textTertiary),
        ),
      ],
    ),
    const SizedBox(height: 40),
    PhoneButton(label: 'Use password', onPressed: _usePassword),
  ];
}
