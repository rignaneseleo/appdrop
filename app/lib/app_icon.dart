import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'phone.dart';
import 'sky.dart';

/// The app's own icon. A crate with its first letter stands in until the icon is here, or if there is none.
class AppIcon extends StatefulWidget {
  const AppIcon(
    this.phone,
    this.release, {
    super.key,
    this.size = 54,
    this.look = CrateLook.waiting,
    this.edge = false,
  });
  final Phone phone;
  final Release release;
  final double size;
  final CrateLook look;

  /// A white edge, so that blue icons stay visible on the sky.
  final bool edge;

  @override
  State<AppIcon> createState() => _AppIconState();
}

class _AppIconState extends State<AppIcon> {
  Uint8List? _icon;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(AppIcon old) {
    super.didUpdateWidget(old);
    if (old.release.sha256 != widget.release.sha256) _load();
  }

  Future<void> _load() async {
    final release = widget.release;
    _icon = widget.phone.knownIcon(release);
    if (_icon != null) return;
    final icon = await widget.phone.icon(release);
    if (mounted && icon != null && release.sha256 == widget.release.sha256) setState(() => _icon = icon);
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final crate = Crate(widget.release.label, size: size, look: widget.look);
    final icon = _icon;
    if (icon == null) return crate;
    final shape = BorderRadius.circular(size * .24);
    return Image.memory(
      icon,
      width: size,
      height: size,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => crate,
      frameBuilder: (_, image, frame, _) => frame == null
          ? crate
          : Transform.rotate(
              angle: widget.look == CrateLook.failed ? -.28 : 0,
              child: Opacity(
                opacity: widget.look == CrateLook.past ? .5 : 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: shape,
                    boxShadow: [
                      BoxShadow(color: const Color(0x33000000), blurRadius: size * .14, offset: Offset(0, size * .05)),
                    ],
                  ),
                  child: Container(
                    foregroundDecoration: widget.edge
                        ? BoxDecoration(
                            borderRadius: shape,
                            border: Border.all(color: Colors.white, width: size * .045),
                          )
                        : null,
                    child: ClipRRect(borderRadius: shape, child: image),
                  ),
                ),
              ),
            ),
    );
  }
}
