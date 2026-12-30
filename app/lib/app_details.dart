import 'package:material_ui/material_ui.dart';

import 'app_icon.dart';
import 'history.dart';
import 'phone.dart';
import 'review.dart';
import 'share.dart';
import 'sky.dart';
import 'ui.dart';

Future<void> showAppDetails(BuildContext context, Phone phone, Release release) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => AppDetails(phone: phone, release: release),
);

/// Everything about one app in the list, and what can be done with it.
class AppDetails extends StatefulWidget {
  const AppDetails({super.key, required this.phone, required this.release});
  final Phone phone;
  final Release release;

  @override
  State<AppDetails> createState() => _AppDetailsState();
}

class _AppDetailsState extends State<AppDetails> {
  late Release r = widget.release;

  /// The new position of the switch while the phone saves it.
  bool? _auto;

  Phone get phone => widget.phone;

  @override
  void initState() {
    super.initState();
    phone.addListener(_changed);
  }

  @override
  void dispose() {
    phone.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final now = phone.releases.where((x) => x.id == r.id).firstOrNull;
    if (now != null && now.isOnList) {
      setState(() => r = now);
    } else if (ModalRoute.of(context)?.isCurrent ?? false) {
      Navigator.pop(context); // uninstalled
    }
  }

  Future<void> _setAuto(bool on) async {
    setState(() => _auto = on);
    final error = await phone.setAuto(r, on);
    if (!mounted) return;
    setState(() => _auto = null);
    context.showError(error);
  }

  @override
  Widget build(BuildContext context) {
    final failed = r.status == 'failed';
    final canRetry = failed && !const ['version_downgrade', 'own_update'].contains(r.errorCode) && !(r.isKeyMismatch && r.isInstalled);
    final permissions = failed ? r.newPermissions : r.permissions;
    const strong = TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: 0);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AppIcon(phone, r, size: 72, look: failed ? CrateLook.failed : CrateLook.landed),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(r.label, style: display(28, color: context.colors.onSurface)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      r.isInstalled ? 'Version ${r.installedVersion}' : 'Not installed',
                      style: context.muted.copyWith(fontSize: 16),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (failed)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Version ${r.versionName} was not installed',
                    style: strong.copyWith(color: context.colors.error),
                  ),
                  const SizedBox(height: 4),
                  Text(failureText(r), style: const TextStyle(fontSize: 15, height: 1.35)),
                ],
              ),
            ),
          if (canRetry)
            FilledButton(
              style: yellowButton,
              onPressed: () {
                final navigator = Navigator.of(context)..pop();
                showReview(navigator.context, phone, r);
              },
              child: const Text('Try again'),
            )
          else if (r.canOpen && !failed)
            FilledButton(style: yellowButton, onPressed: () => phone.open(r), child: const Text('Open')),
          const SizedBox(height: 10),
          if (r.isInstalled && !phone.isPlay)
            MergeSemantics(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Update automatically', style: strong),
                subtitle: const Text(
                  'It asks again if an update needs new permissions.',
                  style: TextStyle(letterSpacing: 0),
                ),
                trailing: Switch(value: _auto ?? r.auto, onChanged: _setAuto),
                onTap: () => _setAuto(!(_auto ?? r.auto)),
              ),
            ),
          ShareButton(phone: phone, release: r, row: true),
          if (r.isInstalled)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                r.isKeyMismatch ? 'Uninstall old version' : 'Uninstall',
                style: strong.copyWith(color: context.colors.error),
              ),
              trailing: Padding(
                padding: const EdgeInsets.only(right: 14),
                child: UIcon('trash', color: context.colors.error),
              ),
              onTap: () => phone.uninstall(r), // Android asks to confirm
            ),
          const Divider(height: 28),
          _Fact(failed ? 'Sent' : 'Installed', dayAndTime(context, r.updatedAt)),
          _Fact('Sent by', r.agent.name),
          if (r.note.isNotEmpty) _Fact('What changed', r.note),
          _Fact(
            failed && r.isUpdate ? 'New permissions' : 'Permissions',
            permissions.isEmpty ? 'None' : permissions.map(permissionName).join(', '),
          ),
          _Fact('Size', r.sizeText),
          _Fact('Package', '${r.packageName}, version code ${r.versionCode}'),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.name, this.value);
  final String name;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 116, child: Text(name, style: context.muted)),
        Expanded(child: SelectableText(value, style: const TextStyle(fontSize: 14, height: 1.43))),
      ],
    ),
  );
}

String failureText(Release r) => switch (r.errorCode) {
  'signature_mismatch' when !r.isInstalled => 'The old version is gone. You can install this one now.',
  'signature_mismatch' =>
    'The installed app was signed with a different key. Uninstall it first, which deletes its data, or rebuild with the same key.',
  'unseen_app' =>
    'This app is already on the phone, signed with a different key. Uninstall it in Android settings, which deletes its data, then try again.',
  'version_downgrade' => 'A newer version is already installed. The agent has to raise the version code.',
  'canceled' => 'You closed the Android confirmation.',
  'incompatible' => 'This build does not support your phone.',
  'storage' => 'Not enough free space.',
  'developer_verification' =>
    'Android blocks apps from unregistered developers. Allow them in Developer options, under "Apps from unverified developers".',
  _ => r.error ?? 'Android did not say why.',
};
