import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

ThemeData appTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF155EEF), brightness: brightness).copyWith(
    primary: dark ? const Color(0xFF84ADFF) : const Color(0xFF155EEF),
    surface: dark ? const Color(0xFF0C0E12) : const Color(0xFFFAFAFA),
    surfaceContainer: dark ? const Color(0xFF181B21) : Colors.white,
    onSurface: dark ? const Color(0xFFF7F7F7) : const Color(0xFF181D27),
    onSurfaceVariant: dark ? const Color(0xFFA4A7AE) : const Color(0xFF535862),
    outlineVariant: dark ? const Color(0xFF373A41) : const Color(0xFFE0E2E6),
    error: dark ? const Color(0xFFF97066) : const Color(0xFFB42318),
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(backgroundColor: scheme.surface, scrolledUnderElevation: 0, centerTitle: false),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(0, 48), shape: shape),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), shape: shape),
    ),
    inputDecorationTheme: InputDecorationTheme(border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
  );
}

/// Lucide icon from assets/icons. Their license, ISC, allows publishing the files.
class UIcon extends StatelessWidget {
  const UIcon(this.name, {super.key, this.color, this.size = 22, this.label});
  final String name;
  final Color? color;
  final double size;
  final String? label;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/icons/$name.svg',
    width: size,
    height: size,
    semanticsLabel: label,
    excludeFromSemantics: label == null,
    colorFilter: ColorFilter.mode(
      color ?? IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface,
      BlendMode.srcIn,
    ),
  );
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.onTap, this.accent});
  final Widget child;
  final VoidCallback? onTap;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: colors.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: accent ?? colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    );
  }
}

class SetupPanel extends StatelessWidget {
  const SetupPanel({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
    required this.action,
    required this.onTap,
  });
  final String icon;
  final String title;
  final String text;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Panel(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UIcon(icon, color: context.colors.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: context.title),
              const SizedBox(height: 2),
              Text(text, style: context.muted),
              const SizedBox(height: 10),
              FilledButton(onPressed: onTap, child: Text(action)),
            ],
          ),
        ),
      ],
    ),
  );
}

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}

extension Styles on BuildContext {
  TextStyle get title => Theme.of(this).textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w600);
  TextStyle get muted =>
      Theme.of(this).textTheme.bodyMedium!.copyWith(color: Theme.of(this).colorScheme.onSurfaceVariant);
  ColorScheme get colors => Theme.of(this).colorScheme;

  void showError(String? message) {
    if (message == null || !mounted) return;
    ScaffoldMessenger.of(this).showSnackBar(SnackBar(content: Text(message)));
  }
}
