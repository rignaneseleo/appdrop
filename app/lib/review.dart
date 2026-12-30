import 'package:material_ui/material_ui.dart';

import 'app_icon.dart';
import 'home.dart';
import 'phone.dart';
import 'share.dart';
import 'sky.dart';
import 'ui.dart';

Future<void> showReview(BuildContext context, Phone phone, Release release) => Navigator.push<void>(
  context,
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => ReviewPage(phone: phone, release: release),
  ),
);

/// The consent screen: who asks, what changes, and what the app can do.
class ReviewPage extends StatefulWidget {
  const ReviewPage({super.key, required this.phone, required this.release});
  final Phone phone;
  final Release release;

  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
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
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final short = MediaQuery.sizeOf(context).height < 740;
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 12),
              children: [
                OnSky(
                  child: DropScene(
                    plane: false,
                    top: top + (short ? 12 : 20),
                    leftCloud: top + (short ? 60 : 130),
                    chuteWidth: short ? 120 : 190,
                    lines: short ? 30 : 46,
                    cargoSize: Size.square(short ? 56 : 84),
                    cargo: AppIcon(widget.phone, r, size: short ? 56 : 84, edge: true),
                    child: Padding(
                      padding: EdgeInsets.only(top: top, left: 8, right: 8),
                      child: SizedBox(
                        height: short ? 196 : 292,
                        width: double.infinity,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            IconButton(
                              tooltip: 'Back',
                              icon: const UIcon('arrow_left', color: Colors.white),
                              onPressed: () => Navigator.pop(context),
                            ),
                            ShareButton(phone: widget.phone, release: r, color: Colors.white),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          '${r.isUpdate ? 'Update' : 'Install'} ${r.label}?',
                          style: display(36, color: context.colors.onSurface),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'From ${r.agent.name}, ${versionText(r)}',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                      ),
                      if (r.note.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(r.note, style: const TextStyle(fontSize: 17, height: 1.35)),
                      ],
                      const SizedBox(height: 18),
                      Text(
                        r.newPermissions.isEmpty
                            ? (r.isUpdate ? 'No new permissions' : 'No permissions')
                            : (r.isUpdate ? 'New permissions' : 'Permissions'),
                        style: context.title,
                      ),
                      if (r.newPermissions.isNotEmpty) const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final p in r.newPermissions)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                              decoration: BoxDecoration(
                                color: context.colors.surfaceContainer,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                permissionName(p),
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                              ),
                            ),
                        ],
                      ),
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        shape: const Border(),
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        expandedAlignment: Alignment.centerLeft,
                        showTrailingIcon: false,
                        title: Text(
                          'Technical details',
                          style: TextStyle(color: context.colors.primary, fontWeight: FontWeight.w700),
                        ),
                        children: [
                          SelectableText(
                            '${r.packageName}\n'
                            'Version code ${r.versionCode}\n'
                            '${r.sizeText}\n'
                            'Signing key ${r.certSha256}',
                            style: context.muted,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 16 + MediaQuery.paddingOf(context).bottom),
            child: Column(
              children: [
                if (widget.phone.isPlay)
                  Text(
                    'In the Google Play version you confirm every update yourself.',
                    style: context.muted,
                    textAlign: TextAlign.center,
                  )
                else
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Install its next updates automatically',
                      style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0),
                    ),
                    subtitle: const Text('It asks again if an update needs new permissions.'),
                    value: _auto,
                    onChanged: (v) => setState(() => _auto = v),
                  ),
                const SizedBox(height: 10),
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
                        style: yellowButton,
                        onPressed: () => _close(() => widget.phone.install(r, auto: _auto && !widget.phone.isPlay)),
                        child: Text(r.isUpdate ? 'Update' : 'Install'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// android.permission.READ_CONTACTS becomes "Read contacts". Custom permissions stay complete.
String permissionName(String permission) {
  const prefix = 'android.permission.';
  if (!permission.startsWith(prefix)) return permission;
  final words = permission.substring(prefix.length).replaceAll('_', ' ').toLowerCase();
  return words.isEmpty ? permission : words[0].toUpperCase() + words.substring(1);
}
