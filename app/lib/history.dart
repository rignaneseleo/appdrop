import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'home.dart';
import 'phone.dart';
import 'share.dart';
import 'ui.dart';

/// Every build the agents sent, newest first, with what happened to it.
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, required this.phone});
  final Phone phone;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  List<Release>? _releases;
  String? _error;
  bool _busy = false;
  bool _again = false;

  @override
  void initState() {
    super.initState();
    widget.phone.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.phone.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    List<Release>? releases;
    String? error;
    try {
      releases = await widget.phone.history();
    } on PlatformException catch (e) {
      error = e.message ?? 'Something went wrong.';
    }
    _busy = false;
    if (!mounted) return;
    setState(() {
      _releases = releases ?? _releases;
      _error = error;
    });
    if (_again) {
      _again = false;
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final releases = _releases;
    final rows = <Widget>[];
    String? day;
    for (final (i, r) in (releases ?? const <Release>[]).indexed) {
      final d = _day(context, r.updatedAt);
      if (d != day) rows.add(Heading(day = d));
      rows.add(_Entry(phone: widget.phone, release: r, previous: _previousInstall(releases!, i)));
    }
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const UIcon('arrow_left'),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('History', style: TextStyle(fontWeight: FontWeight.w600)),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            if (_error != null) Panel(child: Text(_error!)),
            if (releases == null && _error == null)
              const Padding(
                padding: EdgeInsets.only(top: 72),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (releases != null && releases.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 72),
                child: Text('No builds yet', style: context.muted, textAlign: TextAlign.center),
              ),
            ...rows,
          ],
        ),
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({required this.phone, required this.release, required this.previous});
  final Phone phone;
  final Release release;
  final Release? previous;

  @override
  Widget build(BuildContext context) {
    final r = release;
    final (icon, color) = switch (r.status) {
      'installed' => ('package_check', context.colors.primary),
      'failed' => ('package_x', context.colors.error),
      _ => ('package', context.colors.onSurfaceVariant),
    };
    final sent = _day(context, r.createdAt) == _day(context, r.updatedAt)
        ? _time(context, r.createdAt)
        : '${_day(context, r.createdAt)}, ${_time(context, r.createdAt)}';
    return Panel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UIcon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${r.label} ${r.versionName}', style: context.title),
                const SizedBox(height: 2),
                Text(r.isOpen ? outcome(r, previous) : '${outcome(r, previous)}, ${_time(context, r.updatedAt)}'),
                Text('Dropped by ${r.agent.name}, $sent', style: context.muted),
                if (r.status == 'failed') ...[const SizedBox(height: 6), Text(failureText(r), style: context.muted)],
                if (r.note.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(r.note, style: context.muted, maxLines: 3, overflow: TextOverflow.ellipsis),
                ],
              ],
            ),
          ),
          ShareButton(phone: phone, release: r),
        ],
      ),
    );
  }
}

String outcome(Release r, Release? previous) => switch (r.status) {
  'installed' when previous == null => 'Installed',
  'installed' when previous!.versionName == r.versionName => 'Updated',
  'installed' => 'Updated from ${previous!.versionName}',
  'failed' => 'Not installed',
  'rejected' => 'Declined',
  'superseded' => 'Replaced by a newer build',
  'installing' => 'Installing',
  _ => 'Waiting for you',
};

Release? _previousInstall(List<Release> releases, int index) {
  for (final r in releases.skip(index + 1)) {
    if (r.status == 'installed' && r.packageName == releases[index].packageName) return r;
  }
  return null;
}

String _day(BuildContext context, DateTime t) {
  final now = DateTime.now();
  final days = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(t.year, t.month, t.day)).inDays;
  return switch (days) {
    0 => 'Today',
    1 => 'Yesterday',
    _ => MaterialLocalizations.of(context).formatMediumDate(t),
  };
}

String _time(BuildContext context, DateTime t) => MaterialLocalizations.of(
  context,
).formatTimeOfDay(TimeOfDay.fromDateTime(t), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));
