import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Colors of the airdrop scenes. Day in the light theme, night in the dark one.
class Sky {
  const Sky._({
    required this.sky,
    required this.hill,
    required this.night,
    required this.ground,
    required this.cloud,
    required this.stars,
  });

  final Color sky;
  final Color hill;

  /// Behind the older days of the history.
  final Color night;
  final Color ground;
  final Color cloud;
  final bool stars;

  static const navy = Color(0xFF0B1F5C);
  static const yellow = Color(0xFFFFC531);
  static const red = Color(0xFFFF5A3C);

  static const _day = Sky._(
    sky: Color(0xFF1F5BE8),
    hill: Color(0xFF1747BD),
    night: navy,
    ground: Colors.white,
    cloud: Colors.white,
    stars: false,
  );
  static const _night = Sky._(
    sky: Color(0xFF122C7D),
    hill: Color(0xFF0D2061),
    night: Color(0xFF0A1746),
    ground: Color(0xFF0A0F1F),
    cloud: Color(0xFF2B4BA8),
    stars: true,
  );

  static Sky of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? _night : _day;
}

/// White text, and white status bar icons, for anything drawn on the sky.
class OnSky extends StatelessWidget {
  const OnSky({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
    child: IconTheme(
      data: const IconThemeData(color: Colors.white),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: child,
      ),
    ),
  );
}

enum CrateLook { waiting, landed, failed, past }

/// The box an app travels in, with the first letter of its name.
class Crate extends StatelessWidget {
  const Crate(this.label, {super.key, this.size = 54, this.look = CrateLook.waiting});
  final String label;
  final double size;
  final CrateLook look;

  @override
  Widget build(BuildContext context) {
    final letter = label.trim().isEmpty ? '?' : label.trim().characters.first.toUpperCase();
    return ExcludeSemantics(
      child: Transform.rotate(
        angle: look == CrateLook.failed ? -.28 : 0,
        child: CrateBox(
          size: Size.square(size),
          look: look,
          child: Text(
            letter,
            textScaler: TextScaler.noScaling,
            style: TextStyle(fontFamily: 'BagelFatOne', fontSize: size * .48, height: 1, color: Sky.navy),
          ),
        ),
      ),
    );
  }
}

class CrateBox extends StatelessWidget {
  const CrateBox({super.key, required this.size, required this.child, this.look = CrateLook.waiting});
  final Size size;
  final Widget child;
  final CrateLook look;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: size,
    child: CustomPaint(
      painter: _CratePainter(look),
      child: Center(child: child),
    ),
  );
}

class _CratePainter extends CustomPainter {
  const _CratePainter(this.look);
  final CrateLook look;

  @override
  void paint(Canvas canvas, Size size) {
    final (face, dark) = switch (look) {
      CrateLook.waiting => (Sky.yellow, const Color(0xFFE29A0B)),
      CrateLook.landed => (const Color(0xFFBFD6FF), const Color(0xFF8DB2FA)),
      CrateLook.failed => (const Color(0xFFFFC9BD), Sky.red),
      CrateLook.past => (const Color(0xFFD5DAE8), const Color(0xFFAAB3CC)),
    };
    final box = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(math.min(16, size.height * .15)));
    canvas
      ..save()
      ..clipRRect(box)
      ..drawRect(Offset.zero & size, Paint()..color = face)
      ..drawRect(Rect.fromLTRB(0, size.height * .8, size.width, size.height), Paint()..color = dark)
      ..drawRect(Rect.fromLTWH(0, size.height * .14, size.width, size.height * .045), Paint()..color = dark)
      ..restore();
  }

  @override
  bool shouldRepaint(_CratePainter old) => old.look != look;
}

/// Canopy and lines. The lines end [cargoWidth] apart at the bottom edge.
class _ChutePainter extends CustomPainter {
  const _ChutePainter(this.cargoWidth);
  final double cargoWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 240;
    canvas.scale(s);
    final bottom = size.height / s;
    const xs = [0.0, 48.0, 96.0, 144.0, 192.0, 240.0];
    double control(double x) => 120 + (x - 120) * 1.08;
    final line = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.8;
    for (final x in xs) {
      canvas.drawLine(Offset(x, 98), Offset(120 + (x - 120) * cargoWidth / size.width * .92, bottom + 2), line);
    }
    for (var i = 0; i < 5; i++) {
      final (a, b) = (xs[i], xs[i + 1]);
      canvas.drawPath(
        Path()
          ..moveTo(120, 3)
          ..quadraticBezierTo(control(a), -6, a, 100)
          ..quadraticBezierTo((a + b) / 2, 84, b, 100)
          ..quadraticBezierTo(control(b), -6, 120, 3),
        Paint()..color = i.isEven ? Sky.red : Colors.white,
      );
    }
    canvas.drawPath(
      Path()
        ..moveTo(120, 3)
        ..quadraticBezierTo(249, -6, 240, 100)
        ..quadraticBezierTo(216, 84, 192, 100)
        ..quadraticBezierTo(205, 40, 120, 3),
      Paint()..color = Sky.navy.withValues(alpha: .16),
    );
  }

  @override
  bool shouldRepaint(_ChutePainter old) => old.cargoWidth != cargoWidth;
}

/// A small cargo plane flying to the right, 150 by 66.
class PlanePainter extends CustomPainter {
  const PlanePainter({this.spin = 0});

  /// Turns of the propeller.
  final double spin;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 150, size.height / 66);
    final white = Paint()..color = Colors.white;
    final shade = Paint()..color = const Color(0xFFC9D6F5);
    final red = Paint()..color = Sky.red;
    final navy = Paint()..color = Sky.navy;
    canvas
      // Tail fin.
      ..drawPath(
        Path()
          ..moveTo(12, 28)
          ..lineTo(3, 4)
          ..quadraticBezierTo(2, 0, 7, 0)
          ..lineTo(17, 0)
          ..quadraticBezierTo(21, 0, 23, 4)
          ..lineTo(38, 24)
          ..close(),
        red,
      )
      // Far wing.
      ..drawPath(
        Path()
          ..moveTo(74, 20)
          ..lineTo(62, 7)
          ..lineTo(74, 7)
          ..lineTo(96, 20)
          ..close(),
        shade,
      );
    final body = Path()
      ..moveTo(6, 27)
      ..quadraticBezierTo(40, 15, 92, 15)
      ..quadraticBezierTo(138, 15, 141, 34)
      ..quadraticBezierTo(140, 51, 104, 51)
      ..lineTo(58, 51)
      ..quadraticBezierTo(34, 49, 6, 27)
      ..close();
    canvas
      ..drawPath(body, white)
      ..save()
      ..clipPath(body)
      ..drawRect(const Rect.fromLTRB(0, 42, 150, 66), shade)
      ..drawRect(const Rect.fromLTRB(0, 36, 150, 40), red)
      ..restore()
      // Cockpit and windows.
      ..drawPath(
        Path()
          ..moveTo(112, 19)
          ..quadraticBezierTo(128, 21, 133, 29)
          ..lineTo(113, 29)
          ..close(),
        navy,
      );
    for (final x in [48.0, 62.0, 76.0, 90.0]) {
      canvas.drawCircle(Offset(x, 28), 3.2, navy);
    }
    canvas
      // Open cargo door, where the crate leaves.
      ..drawRRect(RRect.fromLTRBR(62, 48, 92, 53, const Radius.circular(2)), navy)
      // Near wing.
      ..drawPath(
        Path()
          ..moveTo(72, 38)
          ..lineTo(98, 38)
          ..lineTo(74, 60)
          ..quadraticBezierTo(71, 63, 66, 63)
          ..lineTo(56, 63)
          ..close(),
        red,
      )
      ..drawOval(
        Rect.fromCenter(center: const Offset(144, 34), width: 5, height: 8 + 30 * math.cos(spin * 2 * math.pi).abs()),
        Paint()..color = Colors.white.withValues(alpha: .75),
      )
      ..drawCircle(const Offset(143, 34), 4, red);
  }

  @override
  bool shouldRepaint(PlanePainter old) => old.spin != spin;
}

/// Sky, two clouds, stars at night, and the hills at the bottom edge.
class SkyPainter extends CustomPainter {
  const SkyPainter(this.colors, {this.right = 72, this.left, this.hills = true});
  final Sky colors;

  /// Distance of the clouds from the top edge. Text is white, so they must stay away from it.
  final double right;
  final double? left;
  final bool hills;

  @override
  void paint(Canvas canvas, Size size) {
    final (w, h) = (size.width, size.height);
    // The front hill covers the last pixels, so no line of sky shows where it meets the ground.
    final sky = Rect.fromLTRB(0, 0, w, hills ? h - 6 : h);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRect(sky, Paint()..color = colors.sky);
    if (colors.stars) drawStars(canvas, sky.size);
    if (left != null) _cloud(canvas, Offset(-w * .1, left!), 120);
    _cloud(canvas, Offset(w * .78, right), 126);
    if (hills) {
      canvas.translate(0, h - 62);
      HillPainter(back: colors.hill, front: colors.ground).paint(canvas, Size(w, 62));
    }
    canvas.restore();
  }

  void _cloud(Canvas canvas, Offset at, double width) {
    final paint = Paint()..color = colors.cloud;
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(width / 100)
      ..drawRRect(RRect.fromLTRBR(1, 14, 99, 40, const Radius.circular(13)), paint)
      ..drawCircle(const Offset(34, 20), 19, paint)
      ..drawCircle(const Offset(64, 21), 15, paint)
      ..restore();
  }

  static void drawStars(Canvas canvas, Size size) {
    final random = math.Random(4);
    final paint = Paint()..color = Colors.white.withValues(alpha: .5);
    for (var i = 0; i < size.height / 9; i++) {
      final x = random.nextDouble() * size.width;
      canvas.drawCircle(Offset(x, random.nextDouble() * size.height), .7 + random.nextDouble(), paint);
    }
  }

  @override
  bool shouldRepaint(SkyPainter old) =>
      old.colors != colors || old.right != right || old.left != left || old.hills != hills;
}

/// Two hills whose tops are in the first 62 pixels. They fill the rest of the height.
class HillPainter extends CustomPainter {
  const HillPainter({required this.back, required this.front});
  final Color back;
  final Color front;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      // Ends a little higher, so its color does not show under the front one.
      ..drawPath(_hill(Size(size.width, size.height - 6), 0, [.55, -.3, .35, .2]), Paint()..color = back)
      ..drawPath(_hill(size, 28, [.1, .75, 0, .25]), Paint()..color = front);
  }

  /// A wave whose height goes through four fractions of 34 pixels.
  Path _hill(Size size, double y, List<double> at) {
    final w = size.width;
    return Path()
      ..moveTo(0, y + 34 * at[0])
      ..cubicTo(w * .3, y + 34 * at[1] * 1.5, w * .55, y + 34 * at[2], w * .75, y + 34 * at[2])
      ..quadraticBezierTo(w * .9, y + 34 * at[2], w, y + 34 * at[3])
      ..lineTo(w, size.height + 1)
      ..lineTo(0, size.height + 1)
      ..close();
  }

  @override
  bool shouldRepaint(HillPainter old) => old.back != back || old.front != front;
}

/// A plane crosses the sky and drops [cargo], which opens a parachute and hangs there.
/// [descent] brings it closer to the ground, [landed] puts it down.
class DropScene extends StatefulWidget {
  const DropScene({
    super.key,
    required this.cargo,
    required this.cargoSize,
    required this.chuteWidth,
    required this.top,
    required this.child,
    this.centerX,
    this.lines = 54,
    this.descent = 0,
    this.landed = false,
    this.plane = true,
    this.hills = true,
    this.leftCloud,
  });

  final Widget cargo;
  final Size cargoSize;
  final double chuteWidth;

  /// Where the open canopy starts, from the top edge.
  final double top;

  /// Center of the parachute from the left edge. Null for the middle.
  final double? centerX;
  final double lines;
  final double descent;
  final bool landed;

  /// False to start with the parachute already open.
  final bool plane;
  final bool hills;
  final double? leftCloud;

  /// Sets the height of the scene and is drawn over it.
  final Widget child;

  @override
  State<DropScene> createState() => _DropSceneState();
}

class _DropSceneState extends State<DropScene> with TickerProviderStateMixin {
  static const _flight = 2300.0;
  static const _fall = 520.0;
  static const _open = 750.0;
  static const _total = 3600;

  late final _drop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _total),
  );
  late final _sway = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600), value: .5);
  late final _descent = AnimationController(vsync: this, value: widget.landed ? 1 : widget.descent);
  late final _land = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
    value: widget.landed ? 1 : 0,
  );
  bool _still = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) {
      _drop.value = 1;
      _sway
        ..stop()
        ..value = .5;
    } else {
      if (!_started) widget.plane && !widget.landed ? _drop.forward() : _drop.value = 1;
      if (!widget.landed) _sway.repeat(reverse: true);
    }
    _started = true;
  }

  @override
  void didUpdateWidget(DropScene old) {
    super.didUpdateWidget(old);
    if (widget.landed && !old.landed) {
      _touchDown();
    } else if (widget.descent != old.descent && !widget.landed) {
      _still
          ? _descent.value = widget.descent
          : _descent.animateTo(widget.descent, duration: const Duration(milliseconds: 600), curve: Curves.easeInOut);
    }
  }

  Future<void> _touchDown() async {
    if (_still) {
      _descent.value = _land.value = 1;
      return;
    }
    try {
      _drop.value = 1;
      await _descent.animateTo(1, duration: const Duration(milliseconds: 1100), curve: Curves.easeInOutSine).orCancel;
      _sway.stop();
      await _land.forward().orCancel;
    } on TickerCanceled {
      // The screen closed first.
    }
  }

  @override
  void dispose() {
    for (final c in [_drop, _sway, _descent, _land]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: SkyPainter(
              Sky.of(context),
              right: math.max(76, widget.top - 50),
              left: widget.leftCloud,
              hills: widget.hills,
            ),
          ),
        ),
      ),
      Positioned.fill(
        child: ClipRect(
          child: RepaintBoundary(
            child: LayoutBuilder(
              builder: (context, box) => AnimatedBuilder(
                animation: Listenable.merge([_drop, _sway, _descent, _land]),
                builder: (_, _) => _scene(box.biggest),
              ),
            ),
          ),
        ),
      ),
      widget.child,
    ],
  );

  Widget _scene(Size size) {
    final cargo = widget.cargoSize;
    final chute = Size(widget.chuteWidth, widget.chuteWidth * 100 / 240 + widget.lines);
    final x = widget.centerX ?? size.width / 2;
    final rest = widget.top + chute.height;
    final floor = math.max(rest, size.height - 26 - cargo.height);
    final planeY = widget.top - 24;

    final ms = _drop.value * _total;
    final over = _flight * (x + 150) / (size.width + 300);
    double phase(double from, double length) => ((ms - from) / length).clamp(0, 1).toDouble();
    final fall = phase(over, _fall);
    final open = phase(over + _fall, _open);
    final settled = Curves.easeOut.transform(phase(over + _fall + _open * .6, 600));

    // Free fall, then the canopy brakes it.
    final opensAt = rest - 42;
    var y = open == 0
        ? planeY + 40 + (opensAt - planeY - 40) * fall * fall
        : opensAt + 42 * Curves.easeOutCubic.transform(open);
    y += (floor - y) * _descent.value;

    final land = _land.value;
    final hop = land > 0 && land < .45 ? math.sin(land / .45 * math.pi) * 9 : 0.0;
    final canopy = Curves.easeOutBack.transform(open);
    final sway =
        (Curves.easeInOutSine.transform(_sway.value) - .5) * .11 * settled * (1 - _descent.value * .7) * (1 - land);
    final tumble = open == 0 ? fall * .5 : .5 * (1 - Curves.easeOutBack.transform(open));

    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (ms < _flight)
          Positioned(
            left: -150 + (size.width + 300) * ms / _flight - 75,
            top: planeY - 22 + 5 * math.sin(ms / 260),
            child: Transform.rotate(
              angle: -.05,
              child: CustomPaint(
                size: const Size(150, 66),
                painter: PlanePainter(spin: ms / 170),
              ),
            ),
          ),
        if (land > 0 && land < 1)
          for (final side in [-1, 1])
            Positioned(
              left: x + side * (cargo.width * .45 + 26 * land) - 9,
              top: y + cargo.height - 12 - 8 * land,
              child: Opacity(
                opacity: (1 - land) * .7,
                child: Container(
                  width: 18,
                  height: 12,
                  decoration: const BoxDecoration(color: Color(0xFFBFD6FF), shape: BoxShape.circle),
                ),
              ),
            ),
        Positioned(
          left: x - math.max(chute.width, cargo.width) / 2,
          top: y - chute.height,
          width: math.max(chute.width, cargo.width),
          height: chute.height + cargo.height,
          child: Opacity(
            opacity: ms < over ? 0 : 1,
            child: Transform.rotate(
              angle: sway,
              alignment: Alignment.topCenter,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.topCenter,
                children: [
                  if (canopy > 0 && land < 1)
                    Opacity(
                      opacity: 1 - Curves.easeIn.transform(land),
                      child: Transform(
                        alignment: Alignment.bottomCenter,
                        transform: Matrix4.rotationZ(-1.5 * Curves.easeIn.transform(land))
                          ..multiply(Matrix4.diagonal3Values(canopy * (1 - land * .4), .35 + .65 * canopy, 1)),
                        child: CustomPaint(size: chute, painter: _ChutePainter(cargo.width)),
                      ),
                    ),
                  Positioned(
                    top: chute.height - 2 - hop,
                    child: Transform.rotate(angle: tumble, child: widget.cargo),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A plane that keeps crossing the sky while there is nothing to drop.
class PatrolPlane extends StatefulWidget {
  const PatrolPlane({super.key});

  @override
  State<PatrolPlane> createState() => _PatrolPlaneState();
}

class _PatrolPlaneState extends State<PatrolPlane> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(seconds: 9));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        ..value = .5;
    } else {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 90,
    child: ClipRect(
      child: LayoutBuilder(
        builder: (_, box) => AnimatedBuilder(
          animation: _controller,
          builder: (_, _) {
            final t = _controller.value;
            return Stack(
              children: [
                Positioned(
                  left: -160 + (box.maxWidth + 170) * t,
                  top: 12 + 6 * math.sin(t * 6 * math.pi),
                  child: Transform.rotate(
                    angle: -.04,
                    child: CustomPaint(
                      size: const Size(150, 66),
                      painter: PlanePainter(spin: t * 50),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
