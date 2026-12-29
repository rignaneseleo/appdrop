import 'package:material_ui/material_ui.dart';

import 'phone.dart';
import 'ui.dart';

class PairingPage extends StatefulWidget {
  const PairingPage({super.key, required this.phone});
  final Phone phone;

  @override
  State<PairingPage> createState() => _PairingPageState();
}

class _PairingPageState extends State<PairingPage> {
  final _link = TextEditingController();
  bool _busy = false;
  String? _error;

  Phone get phone => widget.phone;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _pair(({String server, String code}) target) async {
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
    final fromLink = phone.pairLink;
    final target = parsePairLink(fromLink ?? Uri.tryParse(_link.text.trim()));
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
              fromLink == null ? 'Pair with your server' : 'Pair with this server?',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            if (fromLink == null) ...[
              Text(
                'On your computer, open your AppDrop server, choose "Pair a phone" and scan the code with the camera. '
                'You do this once.',
                style: context.muted,
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _link,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Or paste the pairing link'),
                onChanged: (_) => setState(() => _error = null),
              ),
            ] else if (target == null)
              Text('This link is not a valid pairing link. The server must use HTTPS.', style: context.muted)
            else ...[
              Text(Uri.parse(target.server).authority, style: context.title),
              const SizedBox(height: 8),
              Text(
                phone.state!.paired
                    ? 'This phone is already paired with ${Uri.parse(phone.state!.server!).authority}. Continuing replaces that server.'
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
              onPressed: target == null || _busy ? null : () => _pair(target),
              child: Text(_busy ? 'Pairing…' : 'Pair'),
            ),
            if (fromLink != null) ...[
              const SizedBox(height: 8),
              TextButton(onPressed: _busy ? null : phone.dismissPairLink, child: const Text('Cancel')),
            ],
          ],
        ),
      ),
    );
  }
}
