import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'sky.dart';

ThemeData appTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final ink = dark ? const Color(0xFFF2F5FF) : Sky.navy;
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF1F5BE8), brightness: brightness).copyWith(
    primary: dark ? const Color(0xFF8FB1FF) : const Color(0xFF1747BD),
    surface: dark ? const Color(0xFF0A0F1F) : Colors.white,
    surfaceContainer: dark ? const Color(0xFF18203A) : const Color(0xFFE6EEFF),
    onSurface: ink,
    onSurfaceVariant: dark ? const Color(0xFFB4BEDC) : const Color(0xFF46558A),
    outlineVariant: dark ? const Color(0xFF2B3557) : const Color(0xFFD3DDF7),
    error: dark ? const Color(0xFFFF9C87) : const Color(0xFFB3260B),
  );
  const label = TextStyle(fontFamily: 'Figtree', fontSize: 16, fontWeight: FontWeight.w700);
  const padding = EdgeInsets.symmetric(horizontal: 22);
  return ThemeData(
    fontFamily: 'Figtree',
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: padding,
        shape: const StadiumBorder(),
        textStyle: label,
        backgroundColor: ink,
        foregroundColor: scheme.surface,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: padding,
        shape: const StadiumBorder(),
        textStyle: label,
        foregroundColor: ink,
        side: BorderSide(color: ink, width: 2),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(0, 48), textStyle: label),
    ),
    switchTheme: SwitchThemeData(
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? (dark ? Sky.navy : Colors.white) : scheme.onSurfaceVariant,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: dark ? const Color(0xFF111830) : Colors.white,
      dragHandleColor: scheme.outlineVariant,
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant),
    dialogTheme: DialogThemeData(backgroundColor: dark ? scheme.surfaceContainer : Colors.white),
  );
}

/// The one action that matters on a screen.
final yellowButton = FilledButton.styleFrom(backgroundColor: Sky.yellow, foregroundColor: Sky.navy);

/// Buttons placed on the sky.
final whiteButton = FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Sky.navy);
final skyOutlined = OutlinedButton.styleFrom(
  foregroundColor: Colors.white,
  side: const BorderSide(color: Colors.white, width: 2),
);
final skyLink = TextButton.styleFrom(foregroundColor: Colors.white);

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
  const Panel({super.key, required this.child, this.onTap, this.padding = 16});
  final double padding;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: colors.surfaceContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: EdgeInsets.all(padding), child: child),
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

/// What the version from Google Play cannot do.
class PlayLimits extends StatelessWidget {
  const PlayLimits({super.key});

  static const _limits = [
    "Updates never install by themselves. You confirm each one in AppDrop and in Android's dialog.",
    'AppDrop itself updates only through Google Play. Your agent cannot update it.',
    'It sees only apps that have an icon in your app list. Other apps always look new.',
  ];

  @override
  Widget build(BuildContext context) => Panel(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UIcon('alert_triangle', color: context.colors.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('This is the Google Play version', style: context.title),
              const SizedBox(height: 2),
              Text("Google Play's rules limit what it can do:", style: context.muted),
              for (final limit in _limits)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(child: Text('•  ', style: context.muted)),
                      Expanded(child: Text(limit, style: context.muted)),
                    ],
                  ),
                ),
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
    padding: const EdgeInsets.fromLTRB(0, 12, 0, 14),
    child: Semantics(
      header: true,
      child: Text(text, style: display(22, color: context.colors.onSurface)),
    ),
  );
}

/// Title row of a screen, drawn on the sky.
class SkyBar extends StatelessWidget {
  const SkyBar(this.title, {super.key, this.back = false, this.actions = const []});
  final String title;
  final bool back;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(back ? 8 : 24, 8, 8, 8),
    child: Row(
      children: [
        if (back)
          IconButton(
            tooltip: 'Back',
            icon: const UIcon('arrow_left', color: Colors.white),
            onPressed: () => Navigator.pop(context),
          ),
        Expanded(
          child: Semantics(header: true, child: Text(title, style: display(28))),
        ),
        ...actions,
      ],
    ),
  );
}

/// Big rounded lettering. White unless told otherwise, because most of it sits on the sky.
TextStyle display(double size, {Color color = Colors.white}) =>
    TextStyle(fontFamily: 'BagelFatOne', fontSize: size, height: 1.1, color: color);

extension Styles on BuildContext {
  TextStyle get title => Theme.of(this).textTheme.titleMedium!.copyWith(fontSize: 18, fontWeight: FontWeight.w700);
  TextStyle get muted =>
      Theme.of(this).textTheme.bodyMedium!.copyWith(color: Theme.of(this).colorScheme.onSurfaceVariant);
  ColorScheme get colors => Theme.of(this).colorScheme;

  void showError(String? message) {
    if (message == null || !mounted) return;
    ScaffoldMessenger.of(this).showSnackBar(SnackBar(content: Text(message)));
  }
}
