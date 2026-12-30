import 'package:material_ui/material_ui.dart';

import 'phone.dart';
import 'ui.dart';

/// Shares the APK of [release] as a file. Takes no space when there is no file to share.
class ShareButton extends StatefulWidget {
  const ShareButton({super.key, required this.phone, required this.release, this.color, this.row = false});
  final Phone phone;
  final Release release;
  final Color? color;

  /// A line with a label, for a list of actions.
  final bool row;

  @override
  State<ShareButton> createState() => _ShareButtonState();
}

class _ShareButtonState extends State<ShareButton> {
  bool _busy = false;

  Future<void> _share() async {
    setState(() => _busy = true);
    final error = await widget.phone.share(widget.release);
    if (!mounted) return;
    setState(() => _busy = false);
    context.showError(error);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.release.canShare) return const SizedBox.shrink();
    final color = widget.color ?? (widget.row ? context.colors.onSurface : context.colors.onSurfaceVariant);
    final icon = _busy
        ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: color))
        : UIcon('share', size: widget.row ? 22 : 20, color: color);
    if (widget.row) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Share APK', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: 0)),
        trailing: Padding(padding: const EdgeInsets.only(right: 14), child: icon),
        onTap: _busy ? null : _share,
      );
    }
    return IconButton(tooltip: 'Share APK', onPressed: _busy ? null : _share, icon: icon);
  }
}
