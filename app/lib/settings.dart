import 'package:material_ui/material_ui.dart';

import 'phone.dart';
import 'sky.dart';
import 'ui.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.phone});
  final Phone phone;

  Future<bool> _confirm(BuildContext context, String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action, style: TextStyle(color: context.colors.error)),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListenableBuilder(
      listenable: phone,
      builder: (context, _) => ListView(
        padding: EdgeInsets.only(bottom: 32 + MediaQuery.paddingOf(context).bottom),
        children: [
          OnSky(
            child: CustomPaint(
              painter: SkyPainter(
                Sky.of(context),
                right: MediaQuery.paddingOf(context).top + 40,
                left: MediaQuery.paddingOf(context).top + 84,
              ),
              child: Padding(
                padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top, bottom: 118),
                child: const SkyBar('Settings', back: true),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (phone.isPlay) ...[const Heading('This version'), const PlayLimits()],
                const Heading('Agents'),
                if (phone.agents.isEmpty)
                  Panel(child: Text('No agents yet. Add one on your server page.', style: context.muted)),
                for (final a in phone.agents)
                  Panel(
                    child: Row(
                      children: [
                        const UIcon('key'),
                        const SizedBox(width: 12),
                        Expanded(child: Text(a.name, style: context.title)),
                        TextButton(
                          onPressed: () async {
                            final ok = await _confirm(
                              context,
                              'Revoke ${a.name}?',
                              'It can no longer send apps to this phone. Installed apps stay.',
                              'Revoke',
                            );
                            if (!ok) return;
                            final error = await phone.revokeAgent(a);
                            if (context.mounted) context.showError(error);
                          },
                          child: Text('Revoke', style: TextStyle(color: context.colors.error)),
                        ),
                      ],
                    ),
                  ),
                const Heading('Server'),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(Uri.parse(phone.state?.server ?? '').authority, style: context.title),
                      const SizedBox(height: 2),
                      Text(
                        phone.state?.push ?? false
                            ? 'New builds arrive by push.'
                            : 'Push is not set up on the server, so this phone checks about every 15 minutes.',
                        style: context.muted,
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () async {
                          final ok = await _confirm(
                            context,
                            'Unpair this phone?',
                            'Agents can no longer reach it. Installed apps stay.',
                            'Unpair',
                          );
                          if (!ok || !context.mounted) return;
                          Navigator.pop(context);
                          await phone.unpair();
                        },
                        child: const Text('Unpair'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () async {
                    final error = await phone.browse(privacyUrl);
                    if (context.mounted) context.showError(error);
                  },
                  child: const Text('Privacy policy'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
