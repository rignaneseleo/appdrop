import 'package:material_ui/material_ui.dart';

import 'home.dart';
import 'phone.dart';
import 'ui.dart';

Future<void> showReview(BuildContext context, Phone phone, Release release) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: context.colors.surfaceContainer,
  builder: (_) => ReviewSheet(phone: phone, release: release),
);

/// The consent screen: who asks, what changes, and what the app can do.
class ReviewSheet extends StatefulWidget {
  const ReviewSheet({super.key, required this.phone, required this.release});
  final Phone phone;
  final Release release;

  @override
  State<ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<ReviewSheet> {
  // On by default: approving an app once is meant to be enough for its next builds.
  late bool _auto = widget.release.auto || !widget.release.isInstalled || widget.release.newPermissions.isEmpty;

  Release get r => widget.release;

  Future<void> _close(Future<String?> Function() action) async {
    final page = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    page.pop();
    final error = await action();
    if (error != null) messenger.showSnackBar(SnackBar(content: Text(error)));
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          children: [
            Text(
              '${r.isUpdate ? 'Update' : 'Install'} ${r.label}?',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text('From ${r.agent.name}, ${versionText(r)}', style: context.muted),
            if (r.note.isNotEmpty) ...[const SizedBox(height: 16), Text(r.note)],
            const SizedBox(height: 20),
            Text(
              r.newPermissions.isEmpty
                  ? (r.isUpdate ? 'No new permissions' : 'No permissions')
                  : (r.isUpdate ? 'New permissions' : 'Permissions'),
              style: context.title,
            ),
            for (final p in r.newPermissions)
              Padding(padding: const EdgeInsets.only(top: 4), child: Text(permissionName(p))),
            const SizedBox(height: 8),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              expandedAlignment: Alignment.centerLeft,
              showTrailingIcon: false,
              title: Text('Technical details', style: TextStyle(color: context.colors.primary)),
              children: [
                SelectableText(
                  '${r.packageName}\n'
                  'Version code ${r.versionCode}\n'
                  '${(r.size / 1048576).toStringAsFixed(1)} MB\n'
                  'Signing key ${r.certSha256}',
                  style: context.muted,
                ),
              ],
            ),
          ],
        ),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.paddingOf(context).bottom),
        child: Column(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Install its next updates automatically'),
              subtitle: const Text('It asks again if an update needs new permissions.'),
              value: _auto,
              onChanged: (v) => setState(() => _auto = v),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _close(() => widget.phone.reject(r)),
                    child: const Text('Decline'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => _close(() => widget.phone.install(r, auto: _auto)),
                    child: Text(r.isUpdate ? 'Update' : 'Install'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ],
  );
}

/// android.permission.READ_CONTACTS becomes "Read contacts". Custom permissions stay complete.
String permissionName(String permission) {
  const prefix = 'android.permission.';
  if (!permission.startsWith(prefix)) return permission;
  final words = permission.substring(prefix.length).replaceAll('_', ' ').toLowerCase();
  return words.isEmpty ? permission : words[0].toUpperCase() + words.substring(1);
}
