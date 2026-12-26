import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import '../state/appearance.dart';

class AppColors {
  // The brand colours follow the theme chosen in Settings (see AppTheme).
  static Color primary = const Color(0xFF14493D);
  static Color primaryContainer = const Color(0xFFD7EBE3);
  static Color accent = const Color(0xFF1E8E5A);
  static Color sheen = AppPalette.green.sheen;
  static const surface = Color(0xFFFFFFFF);
  static Color scaffold = const Color(0xFFF6F8F9);
  static const border = Color(0xFFDDE3E8);
  static const muted = Color(0xFF5B6B79); // 5.3:1 on white
  static const danger = Color(0xFFB3261E);
  static const warning = Color(0xFF8A5300); // 6.0:1 on white
  static const warningContainer = Color(0xFFFFF1D6);
  static const dangerContainer = Color(0xFFFDE7E5);
  static const infoContainer = Color(0xFFE6EEF7);
}

/// Spacing scale — every gap and padding in the app comes from here.
class Space {
  static const xs = 4.0;
  static const s = 8.0;
  static const m = 12.0;
  static const l = 16.0;
  static const xl = 24.0;
}

class Breakpoints {
  /// Side-by-side panes (cart + summary, form + history) from here up.
  static const wide = 900.0;

  /// Navigation rail instead of a bottom bar from here up.
  static const rail = 640.0;
}

extension ResponsiveContext on BuildContext {
  double get screenWidth => MediaQuery.sizeOf(this).width;
  bool get isWide => screenWidth >= Breakpoints.wide;
  bool get usesRail => screenWidth >= Breakpoints.rail;
}

/// Puts [palette]'s colours into [AppColors] (read directly by many
/// widgets), then builds the theme from them.
ThemeData buildThemeFor(AppPalette palette) {
  AppColors.primary = palette.primary;
  AppColors.primaryContainer = palette.container;
  AppColors.accent = palette.accent;
  AppColors.sheen = palette.sheen;
  // The page background: a whisper of the theme's colour on soft white.
  AppColors.scaffold = Color.lerp(const Color(0xFFF7F8FA), palette.container, 0.28)!;
  return buildTheme();
}

/// A button's label gives a little while the button is pressed.
Widget _settle(BuildContext context, Set<WidgetState> states, Widget? child) {
  final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  final down = states.contains(WidgetState.pressed) && !still;
  return AnimatedScale(
    scale: down ? 0.96 : 1,
    duration: Duration(milliseconds: down ? 80 : 160),
    curve: Curves.easeOutCubic,
    child: child,
  );
}

ThemeData buildTheme() {
  const fallback = ['NotoSansDevanagari'];
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    primary: AppColors.primary,
    surface: AppColors.surface,
    error: AppColors.danger,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.scaffold,
    // Poppins: clean and modern, with Hindi letters of its own.
    fontFamily: 'Poppins',
    fontFamilyFallback: fallback,
    // Standard (full touch targets) on phone; denser lists and controls on
    // Mac/Windows, where a mouse doesn't need 44pt of slack.
    visualDensity: VisualDensity.adaptivePlatformDensity,
  );
  // Poppins is a wide font: Material's extra letter spacing (made for Roboto)
  // pulls its words apart, so it is taken out; big text sits a little closer.
  TextStyle? near(TextStyle? s, {FontWeight? weight, double spacing = 0}) =>
      s?.copyWith(fontWeight: weight, letterSpacing: spacing);
  final plain = base.textTheme;
  final text = plain.copyWith(
    headlineMedium: near(plain.headlineMedium, spacing: -0.4),
    headlineSmall: near(plain.headlineSmall, weight: FontWeight.w700, spacing: -0.3),
    titleLarge: near(plain.titleLarge, weight: FontWeight.w600, spacing: -0.2),
    titleMedium: near(plain.titleMedium, weight: FontWeight.w600),
    titleSmall: near(plain.titleSmall),
    bodyLarge: near(plain.bodyLarge),
    bodyMedium: near(plain.bodyMedium),
    bodySmall: near(plain.bodySmall),
    labelLarge: near(plain.labelLarge),
    labelMedium: near(plain.labelMedium),
    labelSmall: near(plain.labelSmall),
  );
  const rounded = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(20)));
  return base.copyWith(
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.surface,
      foregroundColor: AppColors.primary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 1,
      // The size is given here: a theme's own text styles carry none, and
      // without one the title was drawn at 14, smaller than the page's text.
      titleTextStyle: text.titleLarge?.copyWith(fontSize: 19, color: AppColors.primary),
    ),
    // Cards lift off the page by a whisper.
    cardTheme: const CardThemeData(
      color: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shadowColor: Color(0x24000000),
      elevation: 1.5,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        side: BorderSide(color: AppColors.border),
      ),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.border, space: 1, thickness: 1),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        borderSide: BorderSide(color: AppColors.border),
      ),
      contentPadding: EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.m),
      isDense: true,
    ),
    // Buttons: rounded, a soft brand-coloured shadow that lifts on hover and
    // settles when pressed, short labels.
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(64, 46)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: Space.xl)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        textStyle: WidgetStatePropertyAll(text.titleSmall?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.2)),
        animationDuration: const Duration(milliseconds: 180),
        elevation: WidgetStateProperty.resolveWith((s) {
          if (s.contains(WidgetState.disabled) || s.contains(WidgetState.pressed)) return 0;
          if (s.contains(WidgetState.hovered)) return 4;
          return 1;
        }),
        shadowColor: WidgetStatePropertyAll(AppColors.primary.withValues(alpha: 0.28)),
        overlayColor: WidgetStatePropertyAll(Colors.white.withValues(alpha: 0.10)),
        foregroundBuilder: _settle,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 46),
        padding: const EdgeInsets.symmetric(horizontal: Space.l),
        foregroundColor: AppColors.primary,
        side: const BorderSide(color: AppColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        animationDuration: const Duration(milliseconds: 180),
        foregroundBuilder: _settle,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 44),
        foregroundColor: AppColors.primary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        side: const WidgetStatePropertyAll(BorderSide(color: AppColors.border)),
      ),
    ),
    chipTheme: const ChipThemeData(
      // No tick inside a chosen chip: the fill shows it is chosen.
      showCheckmark: false,
      side: BorderSide(color: AppColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: rounded,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      clipBehavior: Clip.antiAlias,
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shadowColor: Color(0x33000000),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: Space.l),
      minVerticalPadding: Space.s,
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: QuickPages(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: QuickPages(atOnce: true),
      TargetPlatform.macOS: QuickPages(atOnce: true),
      TargetPlatform.linux: QuickPages(atOnce: true),
    }),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.surface,
      indicatorColor: AppColors.primaryContainer,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: AppColors.surface,
      indicatorColor: AppColors.primaryContainer,
    ),
  );
}

/// A page that opens is simply there: at the counter at once, on a phone
/// after a short glide. The system's own way fades two whole pages into each
/// other for most of a second, which is time to wait and heavy to draw.
class QuickPages extends PageTransitionsBuilder {
  const QuickPages({this.atOnce = false});
  final bool atOnce;

  @override
  Duration get transitionDuration => atOnce ? Duration.zero : const Duration(milliseconds: 150);

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation, Widget child) =>
      atOnce || (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
          ? child
          : SlideTransition(
              position: animation.drive(
                  Tween(begin: const Offset(0.07, 0), end: Offset.zero).chain(CurveTween(curve: Curves.easeOutCubic))),
              child: child,
            );
}
