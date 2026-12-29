import 'package:material_ui/material_ui.dart';

import 'history.dart';
import 'phone.dart';
import 'review.dart';
import 'settings.dart';
import 'share.dart';
import 'ui.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.phone});
  final Phone phone;

  @override
  Widget build(BuildContext context) {
    final state = phone.state!;
    final waiting = phone.releases.where((r) => r.isOpen).toList();
    final seen = <String>{for (final r in waiting) r.packageName};
    final apps = [
      for (final r in phone.releases)
        if (!r.isOpen && r.status != 'rejected' && seen.add(r.packageName)) r,
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('AppDrop', style: TextStyle(fontWeight: FontWeight.w600)),
        actions: [
          IconButton(
            tooltip: 'History',
            icon: const UIcon('history'),
            onPressed: () =>
                Navigator.push(context, MaterialPageRoute<void>(builder: (_) => HistoryPage(phone: phone))),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const UIcon('settings'),
            onPressed: () =>
                Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SettingsPage(phone: phone))),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: phone.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            if (phone.error != null)
              _Setup(
                icon: 'alert_triangle',
                title: 'Not up to date',
                text: phone.error!,
                action: 'Try again',
                onTap: phone.refresh,
              ),
            if (!state.canInstall)
              _Setup(
                icon: 'shield_tick',
                title: 'Allow installs from AppDrop',
                text: 'Android needs this once. You still approve every new app.',
                action: 'Open settings',
                onTap: phone.allowInstalls,
              ),
            if (!state.canNotify)
              _Setup(
                icon: 'bell',
                title: 'Turn on notifications',
                text: 'Without them you only see new builds when you open this app.',
                action: 'Allow',
                onTap: phone.allowNotifications,
              ),
            if (waiting.isNotEmpty) const Heading('Waiting for you'),
            for (final r in waiting) _Waiting(phone: phone, release: r),
            if (apps.isNotEmpty) const Heading('Apps'),
            for (final r in apps) _App(phone: phone, release: r),
            if (phone.loaded && waiting.isEmpty && apps.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 72, 24, 0),
                child: Column(
                  children: [
                    UIcon('package', size: 40, color: context.colors.onSurfaceVariant),
                    const SizedBox(height: 16),
                    Text('No builds yet', style: context.title),
                    const SizedBox(height: 6),
                    Text(
                      phone.agents.isEmpty
                          ? 'Add an agent on your server page, then ask it to deploy an app.'
                          : 'Ask your agent to build an app and deploy it here.',
                      style: context.muted,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Setup extends StatelessWidget {
  const _Setup({
    required this.icon,
    required this.title,
    required this.text,
    required this.action,
    required this.onTap,
  });
  final String icon;
  final String title;
  final String text;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Panel(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UIcon(icon, color: context.colors.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: context.title),
              const SizedBox(height: 2),
              Text(text, style: context.muted),
              const SizedBox(height: 10),
              FilledButton(onPressed: onTap, child: Text(action)),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.phone, required this.release});
  final Phone phone;
  final Release release;

  @override
  Widget build(BuildContext context) {
    final r = release;
    return Panel(
      accent: context.colors.primary,
      onTap: r.progress != null ? null : () => showReview(context, phone, r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(r.label, style: context.title)),
              ShareButton(phone: phone, release: r),
              if (r.progress == null) UIcon('chevron_right', color: context.colors.onSurfaceVariant),
            ],
          ),
          const SizedBox(height: 2),
          Text('${r.isUpdate ? 'Update' : 'New app'} from ${r.agent.name}, ${versionText(r)}', style: context.muted),
          if (r.note.isNotEmpty) ...[const SizedBox(height: 8), Text(r.note)],
          if (r.progress != null) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(value: r.progress! > 100 ? null : r.progress! / 100),
            const SizedBox(height: 6),
            Text(r.progress! > 100 ? 'Installing…' : 'Downloading ${r.progress}%', style: context.muted),
          ] else if (r.status == 'installing') ...[
            const SizedBox(height: 8),
            Text('Not finished yet. Tap to continue.', style: context.muted),
          ],
        ],
      ),
    );
  }
}

class _App extends StatelessWidget {
  const _App({required this.phone, required this.release});
  final Phone phone;
  final Release release;

  @override
  Widget build(BuildContext context) {
    final r = release;
    final failed = r.status == 'failed';
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              UIcon(
                failed ? 'package_x' : 'package_check',
                color: failed ? context.colors.error : context.colors.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.label, style: context.title),
                    Text(
                      failed
                          ? 'Version ${r.versionName} was not installed'
                          : r.isInstalled
                          ? 'Version ${r.installedVersion} from ${r.agent.name}'
                          : 'Uninstalled',
                      style: context.muted,
                    ),
                  ],
                ),
              ),
              ShareButton(phone: phone, release: r),
              if (!failed && r.canOpen) OutlinedButton(onPressed: () => phone.open(r), child: const Text('Open')),
            ],
          ),
          if (failed) ...[
            const SizedBox(height: 10),
            Text(failureText(r)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                if (r.errorCode == 'signature_mismatch' && r.isInstalled)
                  OutlinedButton(onPressed: () => phone.uninstall(r), child: const Text('Uninstall old version')),
                if (r.errorCode != 'version_downgrade' && !(r.errorCode == 'signature_mismatch' && r.isInstalled))
                  FilledButton(onPressed: () => showReview(context, phone, r), child: const Text('Try again')),
              ],
            ),
          ] else if (r.isInstalled)
            Row(
              children: [
                Expanded(child: Text('Update automatically', style: context.muted)),
                Switch(value: r.auto, onChanged: (on) => phone.setAuto(r, on)),
              ],
            ),
        ],
      ),
    );
  }
}

String versionText(Release r) => r.isUpdate && r.installedVersion != r.versionName
    ? '${r.installedVersion} to ${r.versionName}'
    : 'version ${r.versionName}';

String failureText(Release r) => switch (r.errorCode) {
  'signature_mismatch' when !r.isInstalled => 'The old version is gone. You can install this one now.',
  'signature_mismatch' =>
    'The installed app was signed with a different key. Uninstall it first, which deletes its data, or rebuild with the same key.',
  'version_downgrade' => 'A newer version is already installed. The agent has to raise the version code.',
  'canceled' => 'You closed the Android confirmation.',
  'incompatible' => 'This build does not support your phone.',
  'storage' => 'Not enough free space.',
  'developer_verification' =>
    'Android blocks apps from unregistered developers. Allow them in Developer options, under "Apps from unverified developers".',
  _ => r.error ?? 'Android did not say why.',
};
