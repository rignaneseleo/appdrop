import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_details.dart';
import 'app_icon.dart';
import 'phone.dart';
import 'share.dart';
import 'sky.dart';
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
    final sky = Sky.of(context);
    final rows = <Widget>[];
    String? day;
    var night = false;
    for (final (i, r) in (releases ?? const <Release>[]).indexed) {
      final d = _day(context, r.updatedAt);
      if (d != day) {
        // The newest day is in daylight, the older ones are in the night below it.
        if (day != null && !night) {
          night = true;
          rows.add(
            _Band(
              color: sky.sky,
              child: CustomPaint(
                size: const Size(double.infinity, 64),
                painter: HillPainter(back: sky.hill, front: sky.night),
              ),
            ),
          );
        }
        rows.add(
          _Band(
            color: night ? sky.night : sky.sky,
            child: Padding(
              padding: EdgeInsets.fromLTRB(24, night ? 8 : 4, 24, 14),
              child: Semantics(
                header: true,
                child: Text(d, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        );
        day = d;
      }
      final next = i + 1 < releases!.length ? releases[i + 1] : null;
      rows.add(
        _Band(
          color: night ? sky.night : sky.sky,
          child: _Entry(
            phone: widget.phone,
            release: r,
            previous: _previousInstall(releases, i),
            linked: next != null && _day(context, next.updatedAt) == d,
          ),
        ),
      );
    }
    Widget message(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(32, 72, 32, 0),
      child: Text(
        text,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        textAlign: TextAlign.center,
      ),
    );
    return Scaffold(
      backgroundColor: night ? sky.night : sky.sky,
      body: OnSky(
        child: RefreshIndicator(
          edgeOffset: MediaQuery.paddingOf(context).top,
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.only(bottom: 32 + MediaQuery.paddingOf(context).bottom),
            children: [
              CustomPaint(
                painter: SkyPainter(sky, right: MediaQuery.paddingOf(context).top + 14, hills: false),
                child: Padding(
                  padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top, bottom: 24),
                  child: const SkyBar('History', back: true),
                ),
              ),
              if (_error != null) message(_error!),
              if (releases == null && _error == null)
                const Padding(
                  padding: EdgeInsets.only(top: 72),
                  child: Center(child: CircularProgressIndicator(color: Colors.white)),
                ),
              if (releases != null && releases.isEmpty) message('No builds yet'),
              ...rows,
            ],
          ),
        ),
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({required this.phone, required this.release, required this.previous, required this.linked});
  final Phone phone;
  final Release release;
  final Release? previous;

  /// Draws the dotted line down to the next build of the same day.
  final bool linked;

  @override
  Widget build(BuildContext context) {
    final r = release;
    final look = switch (r.status) {
      'installed' => CrateLook.landed,
      'failed' => CrateLook.failed,
      'pending' || 'installing' => CrateLook.waiting,
      _ => CrateLook.past,
    };
    final sent = _day(context, r.createdAt) == _day(context, r.updatedAt)
        ? _time(context, r.createdAt)
        : dayAndTime(context, r.createdAt);
    const small = TextStyle(fontSize: 14, height: 1.4);
    return CustomPaint(
      painter: linked ? const _TrailPainter() : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 4, 26),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIcon(phone, r, size: 50, look: look),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${r.label} ${r.versionName}', style: display(20)),
                  const SizedBox(height: 3),
                  Text(
                    r.isOpen ? outcome(r, previous) : '${outcome(r, previous)}, ${_time(context, r.updatedAt)}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  Text('Dropped by ${r.agent.name}, $sent', style: small),
                  if (r.status == 'failed') Text(failureText(r), style: small),
                  if (r.note.isNotEmpty) Text(r.note, style: small, maxLines: 3, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            ShareButton(phone: phone, release: r, color: Colors.white),
          ],
        ),
      ),
    );
  }
}

/// A strip of sky. One pixel taller than its child, so no gap shows between two of them.
class _Band extends StatelessWidget {
  const _Band({required this.color, required this.child});
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _BandPainter(color), child: child);
}

class _BandPainter extends CustomPainter {
  const _BandPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height + 1), Paint()..color = color);

  @override
  bool shouldRepaint(_BandPainter old) => old.color != color;
}

class _TrailPainter extends CustomPainter {
  const _TrailPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final dot = Paint()..color = Colors.white;
    for (var y = 60.0; y < size.height - 6; y += 10) {
      canvas.drawCircle(Offset(49, y), 1.5, dot);
    }
  }

  @override
  bool shouldRepaint(_TrailPainter old) => false;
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

String dayAndTime(BuildContext context, DateTime t) => '${_day(context, t)}, ${_time(context, t)}';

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
