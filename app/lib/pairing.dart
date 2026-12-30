import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'phone.dart';
import 'sky.dart';
import 'ui.dart';

const guideUrl = 'https://raw.githubusercontent.com/rignaneseleo/appdrop/main/AGENT_SETUP.md';

String setupPrompt(String code) =>
    'Set up AppDrop on this machine, so you can install the Android apps you build on my phone. '
    'Follow $guideUrl. My phone code is $code.';

/// Opens the Claude app with the prompt typed in, or the browser when the app is missing.
/// Format: https://code.claude.com/docs/en/mobile.md#start-a-session-from-a-link
String claudeUrl(String code) => 'https://claude.ai/code/new?q=${Uri.encodeComponent(setupPrompt(code))}';

const _underlined = TextStyle(decoration: TextDecoration.underline, decorationColor: Colors.white);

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
  bool _startingDemo = false;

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

  Future<void> _browse(String url) async {
    final error = await phone.browse(url);
    if (mounted && error != null) setState(() => _error = error);
  }

  Future<void> _tryDemo() async {
    setState(() => _startingDemo = true);
    final error = await phone.tryDemo();
    if (mounted) {
      setState(() {
        _startingDemo = false;
        _error = error;
      });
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
    final sky = Sky.of(context);
    final code = _code;
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: sky.night,
      body: OnSky(
        child: ColoredBox(
          color: sky.sky,
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DropScene(
                        // The plane comes when there is a code to deliver.
                        key: ValueKey(code == null),
                        plane: code != null,
                        top: top + 104,
                        chuteWidth: 250,
                        cargoSize: const Size(270, 104),
                        hills: false,
                        leftCloud: top + 170,
                        cargo: CrateBox(
                          size: const Size(270, 104),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 14, 12, 18),
                            child: FittedBox(
                              child: Column(
                                children: [
                                  Text(
                                    code != null
                                        ? 'Your phone code'
                                        : _error == null
                                        ? 'Getting a code…'
                                        : 'No code yet. Trying again…',
                                    style: const TextStyle(
                                      color: Sky.navy,
                                      fontSize: 15,
                                      height: 1.2,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (code != null) Text(code, style: display(43, color: Sky.navy)),
                                ],
                              ),
                            ),
                          ),
                        ),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(24, top + 24, 24, 0),
                          child: SizedBox(
                            height: 372,
                            width: double.infinity,
                            child: Semantics(header: true, child: Text('Connect your agent', style: display(32))),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (state.play) const PlayLimits(),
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
                            if (code != null) ...[
                              const SizedBox(height: 4),
                              const Text(
                                'Send the setup prompt to the agent on your server. It already contains this code.',
                                style: TextStyle(fontSize: 17, height: 1.35, fontWeight: FontWeight.w600),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 16),
                              FilledButton(
                                style: whiteButton,
                                onPressed: () => _browse(claudeUrl(code)),
                                child: const Text('Open in Claude'),
                              ),
                              const SizedBox(height: 10),
                              OutlinedButton(
                                style: skyOutlined,
                                onPressed: () async {
                                  await Clipboard.setData(ClipboardData(text: setupPrompt(code)));
                                  if (mounted) setState(() => _copied = true);
                                },
                                child: Text(_copied ? 'Copied' : 'Copy the prompt instead'),
                              ),
                              const SizedBox(height: 10),
                              const Text(
                                'In Claude, choose your server. It must be running "claude remote-control".',
                                style: TextStyle(fontSize: 14, height: 1.4),
                                textAlign: TextAlign.center,
                              ),
                            ],
                            if (_error != null) ...[
                              const SizedBox(height: 12),
                              Text(
                                _error!,
                                style: const TextStyle(color: Sky.yellow, fontWeight: FontWeight.w700),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const Spacer(),
                      CustomPaint(
                        painter: HillPainter(back: sky.hill, front: sky.night),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(24, 62, 24, 12 + MediaQuery.paddingOf(context).bottom),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (code != null)
                                const Text(
                                  'Waiting for your agent.\nYou can leave this screen.',
                                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                                  textAlign: TextAlign.center,
                                ),
                              TextButton(
                                style: skyLink,
                                onPressed: _startingDemo ? null : _tryDemo,
                                child: const Text('No server yet? Try the demo', style: _underlined),
                              ),
                              if (!_typing)
                                TextButton(
                                  style: skyLink,
                                  onPressed: () => setState(() => _typing = true),
                                  child: const Text('Use a pairing link instead', style: _underlined),
                                )
                              else ...[
                                const SizedBox(height: 16),
                                TextField(
                                  controller: _link,
                                  autofocus: true,
                                  keyboardType: TextInputType.url,
                                  autocorrect: false,
                                  style: const TextStyle(color: Sky.navy),
                                  decoration: InputDecoration(
                                    hintText: 'Pairing link from your server page',
                                    hintStyle: const TextStyle(color: Color(0xFF46558A)),
                                    filled: true,
                                    fillColor: Colors.white,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(16),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                  onSubmitted: (_) => _openLink(),
                                ),
                                const SizedBox(height: 12),
                                FilledButton(style: yellowButton, onPressed: _openLink, child: const Text('Continue')),
                              ],
                              TextButton(
                                style: skyLink,
                                onPressed: () => _browse(privacyUrl),
                                child: const Text('Privacy policy', style: _underlined),
                              ),
                            ],
                          ),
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
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.only(bottom: 20 + MediaQuery.paddingOf(context).bottom),
        children: [
          OnSky(
            child: CustomPaint(
              painter: SkyPainter(Sky.of(context), right: top + 40, left: top + 140),
              child: Padding(
                padding: EdgeInsets.only(top: top + 70, bottom: 84),
                child: const Center(
                  child: CustomPaint(size: Size(230, 101), painter: PlanePainter()),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text('Connect to this server?', style: display(32, color: context.colors.onSurface)),
                ),
                const SizedBox(height: 12),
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
                const SizedBox(height: 28),
                FilledButton(
                  style: yellowButton,
                  onPressed: target == null || _busy ? null : () => _connect(target),
                  child: Text(_busy ? 'Connecting…' : 'Connect'),
                ),
                const SizedBox(height: 10),
                OutlinedButton(onPressed: _busy ? null : phone.declinePairLink, child: const Text('Cancel')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
