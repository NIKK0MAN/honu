// Sign in (Figma 02d): one centred card with the username, the password and
// the on-screen keyboard under them; Quick Connect swaps the card to its
// code. A wrong password outlines the field and says so; the password is
// never stored.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/jellyfin/find_server.dart';
import '../../core/jellyfin/jellyfin_client.dart';
import '../../ui/controls.dart';
import '../../ui/field.dart';
import '../../ui/focusable.dart';
import '../../ui/nav.dart';
import '../../ui/icons.dart';
import '../../ui/layout.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import 'services.dart';

class SignInPage extends StatefulWidget {
  const SignInPage({
    super.key,
    required this.jellyfin,
    required this.server,
    this.username = '',
  });

  final Jellyfin jellyfin;
  final ServerInfo server;
  final String username;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  late String _username = signInTyped.user.isEmpty
      ? widget.username
      : signInTyped.user;
  // A remembered username goes straight to the password.
  late bool _onPassword = widget.username.isNotEmpty;
  bool _reveal = false;
  bool _quick = false; // showing the Quick Connect code
  String _password = '';
  bool _wrongPassword = false;
  String? _problem;
  bool _busy = false;
  String? _code;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _startQuickConnect();
  }

  Future<void> _startQuickConnect() async {
    try {
      final qc = await widget.jellyfin.startQuickConnect();
      if (!mounted) return;
      setState(() => _code = qc.code);
      var asking = false; // one at a time, however slow the server
      _poll = Timer.periodic(const Duration(seconds: 2), (poll) async {
        if (asking) return;
        asking = true;
        try {
          if (!await widget.jellyfin.quickConnectApproved(qc.secret)) return;
          if (!poll.isActive) return; // left, or signed in by password
          await widget.jellyfin.finishQuickConnect(qc.secret);
          poll.cancel();
          await _done();
        } on JellyfinException {
          // Keep waiting; a dropped request shouldn't end Quick Connect.
        } finally {
          asking = false;
        }
      });
    } on JellyfinException {
      // Quick Connect switched off on the server: password only.
      if (mounted) setState(() => _code = null);
    }
  }

  @override
  void dispose() {
    releaseLayout(this);
    _poll?.cancel();
    _user.dispose();
    _pass.dispose();
    _passNode.dispose();
    super.dispose();
  }

  // Desktop: real text fields instead of the on-screen keyboard.
  late final _user = TextEditingController(text: _username);
  final _pass = TextEditingController();
  final _passNode = FocusNode();

  void _typed(String Function(String) edit) => setState(() {
    if (_onPassword) {
      _password = edit(_password);
    } else {
      _username = edit(_username);
    }
    _wrongPassword = false;
  });

  /// Next on the username moves to the password; Sign in on the password.
  void _action() {
    if (!_onPassword) {
      if (_username.trim().isNotEmpty) setState(() => _onPassword = true);
      return;
    }
    _signIn();
  }

  /// The window's layout waits while a code shows: the new page would ask
  /// for another.
  void _showCode(bool on) {
    on ? layoutHeldBy.value = this : releaseLayout(this);
    setState(() => _quick = on);
  }

  Future<void> _signIn() async {
    if (_username.isEmpty || _busy) return;
    layoutHeldBy.value = this;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await widget.jellyfin.signIn(_username.trim(), _password);
      await _done();
    } on JellyfinException catch (e) {
      if (!mounted) return;
      setState(() {
        _wrongPassword = e.error == JellyfinError.unauthorized;
        _problem = _wrongPassword
            ? 'Wrong password.'
            : 'Can’t reach ${widget.server.name}.';
      });
    } finally {
      if (!_quick) releaseLayout(this); // a code showing keeps it
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _done() async {
    _poll?.cancel();
    if (!mounted) return;
    final services = HonuServices.of(context);
    await services.store.save(
      widget.jellyfin,
      serverName: widget.server.name,
      serverId: widget.server.id,
    );
    if (mounted) services.goHome(context, widget.jellyfin);
  }

  /// TV: the keyboard, kept (and its focus) as it moves between fields.
  final _keyboard = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final code = _code;
    final quick = _quick && code != null;
    return PopScope(
      // B on the Quick Connect code goes back to the password.
      canPop: !_quick,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _showCode(false);
      },
      child: Scaffold(
        body: Stack(
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      HonuText.label(widget.server.name),
                      style: HonuText.labelStyle.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      quick ? 'Quick Connect' : 'Sign in',
                      style: HonuText.title.copyWith(color: c.textPrimary),
                    ),
                    const SizedBox(height: 40),
                    if (quick)
                      ..._quickConnect(c, code)
                    else if (desktopLayout)
                      ..._desktopForm(c)
                    else
                      ..._form(c),
                  ],
                ),
              ),
            ),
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
      ),
    );
  }

  /// What went wrong, else a word before a password goes unencrypted.
  late final _warning = isExposed(widget.jellyfin.baseUrl)
      ? exposedWarning
      : null;

  Widget? get _problemText => (_problem ?? _warning) == null
      ? null
      : Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Text(
            _problem ?? _warning!,
            textAlign: TextAlign.center,
            style: HonuText.bodySmall.copyWith(color: context.colors.error),
          ),
        );

  /// TV: the two fields; the one being typed into is the pill on top of
  /// the keyboard. Show and Quick Connect under them.
  List<Widget> _form(HonuColors c) {
    Widget field(bool password) {
      final label = password ? 'Password' : 'Username';
      final value = password ? _password : _username;
      final obscure = password && !_reveal;
      final error = password && _wrongPassword;
      if (_onPassword != password) {
        return HonuField(
          label: label,
          value: value,
          obscure: obscure,
          error: error,
          onSelect: () => setState(() => _onPassword = password),
        );
      }
      return HonuKeyboard(
        key: _keyboard,
        width: 592,
        fieldWidth: 480,
        field: HonuField.bare(
          label: label,
          value: value,
          obscure: obscure,
          error: error,
        ),
        symbols: true,
        autofocus: true,
        onKey: (k) => _typed((s) => s + k),
        onDelete: () =>
            _typed((s) => s.isEmpty ? '' : s.substring(0, s.length - 1)),
        onClear: () => _typed((_) => ''),
        action: !_onPassword
            ? 'Next'
            : _busy
            ? 'Signing in…'
            : 'Sign in',
        onAction: _action,
      );
    }

    return [
      field(false),
      const SizedBox(height: 16),
      field(true),
      ?_problemText,
      const SizedBox(height: 16),
      Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          // Passwords can be shown to check them on the TV.
          HonuButton(
            label: _reveal ? 'Hide password' : 'Show password',
            size: HonuButtonSize.small,
            onPressed: () => setState(() => _reveal = !_reveal),
          ),
          if (_code != null)
            HonuButton(
              label: 'Quick Connect',
              size: HonuButtonSize.small,
              onPressed: () => _showCode(true),
            ),
        ],
      ),
    ];
  }

  /// Desktop (no on-screen keyboard): the two fields, Sign in under them,
  /// Quick Connect last. Return moves from the username to the password,
  /// then signs in.
  List<Widget> _desktopForm(HonuColors c) => [
    HonuTextField(
      label: 'Username',
      controller: _user,
      autofocus: widget.username.isEmpty,
      onChanged: (v) => setState(() {
        _username = v;
        _wrongPassword = false;
        if (layoutFollowsWindow) {
          signInTyped = (server: signInTyped.server, user: v);
        }
      }),
      onSubmitted: (_) => _passNode.requestFocus(),
    ),
    const SizedBox(height: 16),
    HonuTextField(
      label: 'Password',
      controller: _pass,
      focusNode: _passNode,
      autofocus: widget.username.isNotEmpty,
      obscure: !_reveal,
      error: _wrongPassword,
      trailing: HonuFocusable(
        semanticLabel: _reveal ? 'Hide password' : 'Show password',
        onSelect: () => setState(() => _reveal = !_reveal),
        builder: (context, lit) => Container(
          foregroundDecoration: focusRing(context, lit),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(
            _reveal ? 'Hide' : 'Show',
            style: HonuText.tileTitle.copyWith(
              color: lit ? c.textPrimary : c.textSecondary,
            ),
          ),
        ),
      ),
      onChanged: (v) => setState(() {
        _password = v;
        _wrongPassword = false;
      }),
      onSubmitted: (_) => _signIn(),
    ),
    ?_problemText,
    const SizedBox(height: 32),
    HonuButton(
      label: _busy ? 'Signing in…' : 'Sign in',
      lit: true,
      onPressed: _username.trim().isEmpty ? null : _signIn,
    ),
    if (_code != null) ...[
      const SizedBox(height: 16),
      HonuButton(
        label: 'Quick Connect',
        size: HonuButtonSize.small,
        onPressed: () => _showCode(true),
      ),
    ],
  ];

  List<Widget> _quickConnect(HonuColors c, String code) => [
    // The one deliberate size outside the type scale.
    Text(
      '${code.substring(0, 3)} ${code.substring(3)}',
      style: HonuText.labelStyle.copyWith(
        fontSize: 112,
        letterSpacing: 4,
        color: c.textPrimary,
      ),
    ),
    const SizedBox(height: 16),
    Text(
      'Enter this code on a signed-in device.',
      textAlign: TextAlign.center,
      style: HonuText.body.copyWith(color: c.textSecondary),
    ),
    const SizedBox(height: 18),
    Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: c.accentSage,
          ),
        ),
        Text(
          HonuText.label('Waiting'),
          style: HonuText.labelStyle.copyWith(color: c.textTertiary),
        ),
      ],
    ),
    const SizedBox(height: 32),
    HonuButton(
      label: 'Use password',
      size: HonuButtonSize.small,
      lit: desktopLayout,
      autofocus: true,
      onPressed: () => _showCode(false),
    ),
  ];
}
