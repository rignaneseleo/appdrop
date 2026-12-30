import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_details.dart';
import 'app_icon.dart';
import 'history.dart';
import 'phone.dart';
import 'review.dart';
import 'settings.dart';
import 'share.dart';
import 'sky.dart';
import 'ui.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.phone});
  final Phone phone;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  /// The release under the parachute. It stays there to land once it is installed.
  int? _flying;

  Phone get phone => widget.phone;

  @override
  Widget build(BuildContext context) {
    final state = phone.state!;
    final waiting = phone.releases.where((r) => r.isOpen).toList();
    final seen = <String>{for (final r in waiting) r.packageName};
    final apps = [
      for (final r in phone.releases)
        if (!r.isOpen && r.status != 'rejected' && seen.add(r.packageName) && r.isOnList) r,
    ];
    final busy = waiting.where((r) => r.progress != null);
    final hero =
        busy.firstOrNull ??
        waiting.firstOrNull ??
        phone.releases.where((r) => r.id == _flying && r.status == 'installed' && r.isInstalled).firstOrNull;
    _flying = hero?.id;
    final bar = SkyBar(
      'AppDrop',
      actions: [
        IconButton(
          tooltip: 'History',
          icon: const UIcon('history', color: Colors.white),
          onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => HistoryPage(phone: phone))),
        ),
        IconButton(
          tooltip: 'Settings',
          icon: const UIcon('settings', color: Colors.white),
          onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SettingsPage(phone: phone))),
        ),
      ],
    );
    return Scaffold(
      body: RefreshIndicator(
        edgeOffset: MediaQuery.paddingOf(context).top,
        onRefresh: phone.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: 32 + MediaQuery.paddingOf(context).bottom),
          children: [
            OnSky(
              child: hero != null
                  ? _Arriving(key: ValueKey(hero.id), phone: phone, release: hero, bar: bar)
                  : CustomPaint(
                      painter: SkyPainter(
                        Sky.of(context),
                        right: MediaQuery.paddingOf(context).top + 72,
                        left: MediaQuery.paddingOf(context).top + 100,
                      ),
                      child: SafeArea(
                        bottom: false,
                        child: Column(
                          children: [
                            bar,
                            if (phone.loaded && apps.isEmpty) _NoBuilds(phone: phone) else const PatrolPlane(),
                            const SizedBox(height: 62),
                          ],
                        ),
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (phone.error != null)
                    SetupPanel(
                      icon: 'alert_triangle',
                      title: 'Not up to date',
                      text: phone.error!,
                      action: 'Try again',
                      onTap: phone.refresh,
                    ),
                  if (!state.canInstall)
                    SetupPanel(
                      icon: 'shield_tick',
                      title: 'Allow installs from AppDrop',
                      text: 'Android needs this once. You still approve every new app.',
                      action: 'Open settings',
                      onTap: phone.allowInstalls,
                    ),
                  if (!state.canNotify)
                    SetupPanel(
                      icon: 'bell',
                      title: 'Turn on notifications',
                      text: 'Without them you only see new builds when you open this app.',
                      action: 'Allow',
                      onTap: phone.allowNotifications,
                    ),
                  if (waiting.length > 1) const Heading('Next to land'),
                  for (final r in waiting)
                    if (r != hero) _Next(phone: phone, release: r),
                  if (apps.isNotEmpty) const Heading('On this phone'),
                  for (final r in apps) _App(phone: phone, release: r),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The newest build, under its parachute.
class _Arriving extends StatelessWidget {
  const _Arriving({super.key, required this.phone, required this.release, required this.bar});
  final Phone phone;
  final Release release;
  final Widget bar;

  @override
  Widget build(BuildContext context) {
    final r = release;
    final landed = r.status == 'installed';
    final progress = r.progress;
    final top = MediaQuery.paddingOf(context).top;
    final review = landed || progress != null ? null : () => showReview(context, phone, r);
    const small = TextStyle(fontSize: 15, height: 1.35, fontWeight: FontWeight.w600);
    // The column beside the parachute is narrow, so its text grows less than the rest.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.25,
      child: DropScene(
        top: top + 126,
        centerX: 102,
        leftCloud: top + 268,
        chuteWidth: 160,
        cargoSize: const Size.square(66),
        cargo: AppIcon(phone, r, size: 66, edge: true),
        descent: progress != null
            ? .15 + .7 * (progress.clamp(0, 100) / 100)
            : r.status == 'installing'
            ? .85
            : 0,
        landed: landed,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: top + 420),
          child: Padding(
            padding: EdgeInsets.only(top: top),
            child: Column(
              children: [
                bar,
                const SizedBox(height: 82),
                Padding(
                  padding: const EdgeInsets.fromLTRB(198, 0, 16, 72),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        landed
                            ? 'Landed'
                            : progress != null
                            ? 'On its way down'
                            : 'Waiting for you',
                        style: small,
                      ),
                      GestureDetector(
                        onTap: review,
                        child: Text(
                          r.label,
                          style: display(_nameSize(r.label)),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        landed
                            ? 'Version ${r.versionName} is installed.'
                            : '${r.isUpdate ? 'Update' : 'New app'} from ${r.agent.name}, ${versionText(r)}',
                        style: small,
                      ),
                      const SizedBox(height: 12),
                      if (landed) ...[
                        if (r.canOpen)
                          FilledButton(style: yellowButton, onPressed: () => phone.open(r), child: const Text('Open')),
                      ] else if (progress != null)
                        Text(
                          progress > 100 ? 'Installing…' : 'Downloading $progress%',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                        )
                      else
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            FilledButton(
                              style: yellowButton,
                              onPressed: review,
                              child: Text(r.status == 'installing' ? 'Continue' : 'Review'),
                            ),
                            ShareButton(phone: phone, release: r, color: Colors.white),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Small enough for the longest word to stay on one line.
double _nameSize(String label) {
  final longest = label.split(RegExp(r'\s+')).fold(0, (n, word) => word.length > n ? word.length : n);
  return longest <= 6
      ? 34
      : longest <= 9
      ? 24
      : 18;
}

/// Another build waiting for an answer.
class _Next extends StatelessWidget {
  const _Next({required this.phone, required this.release});
  final Phone phone;
  final Release release;

  @override
  Widget build(BuildContext context) {
    final r = release;
    void review() => showReview(context, phone, r);
    return _Tile(
      icon: AppIcon(phone, r, size: 52),
      title: r.label,
      text: '${r.isUpdate ? 'Update' : 'New app'} from ${r.agent.name}, ${versionText(r)}',
      onTap: review,
      action: FilledButton(style: yellowButton, onPressed: review, child: const Text('Review')),
    );
  }
}

/// An app on the phone, or one that could not be installed. A tap opens the rest.
class _App extends StatelessWidget {
  const _App({required this.phone, required this.release});
  final Phone phone;
  final Release release;

  @override
  Widget build(BuildContext context) {
    final r = release;
    final failed = r.status == 'failed';
    return _Tile(
      icon: AppIcon(phone, r, size: 52, look: failed ? CrateLook.failed : CrateLook.landed),
      title: r.label,
      text: failed ? '${r.versionName} was not installed' : '${r.installedVersion} from ${r.agent.name}',
      error: failed,
      onTap: () => showAppDetails(context, phone, r),
      action: failed
          ? Padding(
              padding: const EdgeInsets.only(right: 12),
              child: UIcon('chevron_right', color: context.colors.onSurfaceVariant),
            )
          : r.canOpen
          ? FilledButton(onPressed: () => phone.open(r), child: const Text('Open'))
          : null,
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.title,
    required this.text,
    required this.onTap,
    this.action,
    this.error = false,
  });
  final Widget icon;
  final String title;
  final String text;
  final VoidCallback onTap;
  final Widget? action;
  final bool error;

  @override
  Widget build(BuildContext context) => Panel(
    onTap: onTap,
    padding: 14,
    child: Row(
      children: [
        icon,
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: context.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(
                text,
                style: error
                    ? context.muted.copyWith(color: context.colors.error, fontWeight: FontWeight.w600)
                    : context.muted,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        if (action != null) ...[const SizedBox(width: 10), action!],
      ],
    ),
  );
}

String versionText(Release r) => r.isUpdate && r.installedVersion != r.versionName
    ? '${r.installedVersion} to ${r.versionName}'
    : 'version ${r.versionName}';

class _NoBuilds extends StatefulWidget {
  const _NoBuilds({required this.phone});
  final Phone phone;

  @override
  State<_NoBuilds> createState() => _NoBuildsState();
}

/// The test app follows the setup within seconds, so look for it even if no push arrives.
class _NoBuildsState extends State<_NoBuilds> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused) widget.phone.refresh();
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const SizedBox(height: 24),
      const PatrolPlane(),
      const SizedBox(height: 40),
      Text(widget.phone.releases.isEmpty ? 'No builds yet' : 'No apps here now', style: display(30)),
      Padding(
        padding: const EdgeInsets.fromLTRB(32, 10, 32, 60),
        child: Text(
          widget.phone.agents.isEmpty
              ? 'Add an agent on your server page, then ask it to deploy an app.'
              : 'Ask your agent to build an app and deploy it here.',
          style: const TextStyle(fontSize: 17, height: 1.35, fontWeight: FontWeight.w600),
          textAlign: TextAlign.center,
        ),
      ),
    ],
  );
}
