import 'package:material_ui/material_ui.dart';

import 'phone.dart';
import 'ui.dart';

/// Shares the APK of [release] as a file. Takes no space when there is no file to share.
class ShareButton extends StatefulWidget {
  const ShareButton({super.key, required this.phone, required this.release});
  final Phone phone;
  final Release release;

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
    return IconButton(
      tooltip: 'Share APK',
      onPressed: _busy ? null : _share,
      icon: _busy
          ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
          : UIcon('share', size: 20, color: context.colors.onSurfaceVariant),
    );
  }
}
