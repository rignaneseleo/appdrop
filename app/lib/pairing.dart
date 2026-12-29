import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'phone.dart';
import 'ui.dart';

const guideUrl = 'https://raw.githubusercontent.com/rignaneseleo/appdrop/main/AGENT_SETUP.md';

String setupPrompt(String code) =>
    'Set up AppDrop on this machine, so you can install the Android apps you build on my phone. '
    'Follow $guideUrl. My phone code is $code.';

/// Opens the Claude app with the prompt typed in, or the browser when the app is missing.
/// Format: https://code.claude.com/docs/en/mobile.md#start-a-session-from-a-link
String claudeUrl(String code) => 'https://claude.ai/code/new?q=${Uri.encodeComponent(setupPrompt(code))}';

/// First screen: permissions, then a short code that the agent's server answers.
class ConnectPage extends StatefulWidget {
  const ConnectPage({super.key, required this.phone});
  final Phone phone;

  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> with WidgetsBindingObserver {
  final _link = TextEditingController();
  Timer? _timer;
  String? _code;
  String? _error;
  bool _asking = false;
  bool _typing = false;
  bool _copied = false;

  Phone get phone => widget.phone;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _link.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
    } else if (state == AppLifecycleState.paused) {
      _timer?.cancel(); // a push wakes the phone instead
    }
  }

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _ask());
    _ask();
  }

  /// Keeps a valid code on screen and looks for an answer to it.
  Future<void> _ask() async {
    if (_asking) return;
    _asking = true;
    try {
      final code = await phone.connectCode();
      if (mounted) {
        setState(() {
          _code = code;
          _error = null;
        });
      }
      await phone.checkOffer();
    } on PlatformException catch (e) {
      // http_404: the code expired, the next round shows a new one.
      if (mounted && e.code != 'http_404') setState(() => _error = e.message);
    } finally {
      _asking = false;
    }
  }

  void _openLink() {
    final link = Uri.tryParse(_link.text.trim());
    if (parsePairLink(link) == null) {
      setState(() => _error = 'This is not a valid pairing link. The server must use HTTPS.');
    } else {
      phone.openPairLink(link!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = phone.state!;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 40, 20, 24),
          children: [
            Text(
              'Connect your agent',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text('You do this once. Then the apps your agent builds arrive here.', style: context.muted),
            const SizedBox(height: 24),
            if (!state.canNotify)
              SetupPanel(
                icon: 'bell',
                title: 'Turn on notifications',
                text: 'So you know when a new build is ready.',
                action: 'Allow',
                onTap: phone.allowNotifications,
              ),
            if (!state.canInstall)
              SetupPanel(
                icon: 'shield_tick',
                title: 'Allow installs from AppDrop',
                text: 'Android needs this once. You still approve every new app.',
                action: 'Open settings',
                onTap: phone.allowInstalls,
              ),
            Panel(
              accent: context.colors.primary,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Your phone code', style: context.title),
                  const SizedBox(height: 12),
                  if (_code == null)
                    Text(_error == null ? 'Getting a code…' : 'No code yet. Trying again…', style: context.muted)
                  else ...[
                    SelectableText(
                      _code!,
                      style: Theme.of(context).textTheme.displaySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        letterSpacing: 2,
                        color: context.colors.primary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Send the setup prompt to the agent on your server. It already contains this code.',
                      style: context.muted,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () async {
                        final error = await phone.browse(claudeUrl(_code!));
                        if (mounted && error != null) setState(() => _error = error);
                      },
                      child: const Text('Open in Claude'),
                    ),
                    const SizedBox(height: 8),
                    Text('Choose your server there. It must be running "claude remote-control".', style: context.muted),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: setupPrompt(_code!)));
                        if (mounted) setState(() => _copied = true);
                      },
                      child: Text(_copied ? 'Copied' : 'Copy the prompt instead'),
                    ),
                    const SizedBox(height: 16),
                    const LinearProgressIndicator(),
                    const SizedBox(height: 8),
                    Text('Waiting for your agent. You can leave this screen.', style: context.muted),
                  ],
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_error!, style: TextStyle(color: context.colors.error)),
              ),
            if (!_typing)
              TextButton(
                onPressed: () => setState(() => _typing = true),
                child: const Text('Use a pairing link instead'),
              )
            else ...[
              const SizedBox(height: 8),
              TextField(
                controller: _link,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Pairing link from your server page'),
                onSubmitted: (_) => _openLink(),
              ),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _openLink, child: const Text('Continue')),
            ],
          ],
        ),
      ),
    );
  }
}

/// "Connect to this server?", from a short code, a QR code or a pasted link.
class ConfirmPage extends StatefulWidget {
  const ConfirmPage({super.key, required this.phone});
  final Phone phone;

  @override
  State<ConfirmPage> createState() => _ConfirmPageState();
}

class _ConfirmPageState extends State<ConfirmPage> {
  bool _busy = false;
  String? _error;

  Phone get phone => widget.phone;

  Future<void> _connect(({String server, String code}) target) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await phone.pair(target.server, target.code);
    if (error == null) phone.dismissPairLink();
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = parsePairLink(phone.pairLink);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 48, 20, 20),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: UIcon('phone', size: 36, color: context.colors.primary),
            ),
            const SizedBox(height: 20),
            Text(
              'Connect to this server?',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            if (target == null)
              Text('This link is not a valid pairing link. The server must use HTTPS.', style: context.muted)
            else ...[
              Text(Uri.parse(target.server).authority, style: context.title),
              const SizedBox(height: 8),
              Text(
                phone.state!.paired
                    ? 'This phone is already connected to ${Uri.parse(phone.state!.server!).authority}. Continuing replaces that server.'
                    : 'Its agents will be able to ask you to install apps. Continue only if this server is yours.',
                style: context.muted,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!, style: TextStyle(color: context.colors.error)),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: target == null || _busy ? null : () => _connect(target),
              child: Text(_busy ? 'Connecting…' : 'Connect'),
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: _busy ? null : phone.declinePairLink, child: const Text('Cancel')),
          ],
        ),
      ),
    );
  }
}
