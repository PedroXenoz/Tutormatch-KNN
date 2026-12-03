import 'package:flutter/material.dart';

abstract final class AppColors {
  static const orange = Color(0xFFDE5D35);
}

@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.cream,
    required this.creamSoft,
    required this.card,
    required this.creamBorder,
    required this.orange,
    required this.ink,
    required this.muted,
    required this.error,
    required this.success,
  });

  static const light = AppPalette(
    cream: Color(0xFFF5EFE6),
    creamSoft: Color(0xFFFAF7F2),
    card: Colors.white,
    creamBorder: Color(0xFFEADFCF),
    orange: AppColors.orange,
    ink: Color(0xFF161514),
    muted: Color(0xFF635E59),
    error: Color(0xFFB3341A),
    success: Color(0xFF3E7B4F),
  );

  static const dark = AppPalette(
    cream: Color(0xFF171614),
    creamSoft: Color(0xFF211F1D),
    card: Color(0xFF2A2724),
    creamBorder: Color(0xFF403A34),
    orange: AppColors.orange,
    ink: Color(0xFFF5EFE6),
    muted: Color(0xFFBDB4AA),
    error: Color(0xFFFF8A80),
    success: Color(0xFF8BCF97),
  );

  final Color cream;
  final Color creamSoft;
  final Color card;
  final Color creamBorder;
  final Color orange;
  final Color ink;
  final Color muted;
  final Color error;
  final Color success;

  static AppPalette of(BuildContext context) =>
      Theme.of(context).extension<AppPalette>() ?? light;

  @override
  AppPalette copyWith({
    Color? cream,
    Color? creamSoft,
    Color? card,
    Color? creamBorder,
    Color? orange,
    Color? ink,
    Color? muted,
    Color? error,
    Color? success,
  }) {
    return AppPalette(
      cream: cream ?? this.cream,
      creamSoft: creamSoft ?? this.creamSoft,
      card: card ?? this.card,
      creamBorder: creamBorder ?? this.creamBorder,
      orange: orange ?? this.orange,
      ink: ink ?? this.ink,
      muted: muted ?? this.muted,
      error: error ?? this.error,
      success: success ?? this.success,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      cream: Color.lerp(cream, other.cream, t)!,
      creamSoft: Color.lerp(creamSoft, other.creamSoft, t)!,
      card: Color.lerp(card, other.card, t)!,
      creamBorder: Color.lerp(creamBorder, other.creamBorder, t)!,
      orange: Color.lerp(orange, other.orange, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      error: Color.lerp(error, other.error, t)!,
      success: Color.lerp(success, other.success, t)!,
    );
  }
}

extension AppPaletteContext on BuildContext {
  AppPalette get appPalette => AppPalette.of(this);
}

ThemeData buildAppTheme({Brightness brightness = Brightness.light}) {
  final palette = brightness == Brightness.dark
      ? AppPalette.dark
      : AppPalette.light;
  final interactionOverlay = WidgetStateProperty.resolveWith<Color?>((states) {
    if (states.contains(WidgetState.disabled)) return Colors.transparent;
    if (states.contains(WidgetState.pressed)) {
      return palette.orange.withValues(alpha: 0.14);
    }
    if (states.contains(WidgetState.hovered) ||
        states.contains(WidgetState.focused)) {
      return palette.orange.withValues(alpha: 0.08);
    }
    return null;
  });
  final scheme =
      ColorScheme.fromSeed(
        seedColor: palette.orange,
        brightness: brightness,
        surface: palette.card,
        error: palette.error,
      ).copyWith(
        primary: palette.orange,
        onPrimary: palette.cream,
        secondary: palette.ink,
        onSecondary: palette.cream,
        surface: palette.card,
        onSurface: palette.ink,
        surfaceContainerHighest: palette.creamSoft,
        error: palette.error,
      );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    extensions: [palette],
    fontFamily: 'PlusJakartaSans',
    hoverColor: palette.orange.withValues(alpha: 0.08),
    focusColor: palette.orange.withValues(alpha: 0.08),
    splashColor: palette.orange.withValues(alpha: 0.14),
    scaffoldBackgroundColor: palette.cream,
    appBarTheme: AppBarTheme(
      backgroundColor: palette.cream,
      foregroundColor: palette.ink,
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        color: palette.ink,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
    ),
    cardTheme: CardThemeData(
      color: palette.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: palette.creamBorder),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.card,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: BorderSide(color: palette.creamBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: BorderSide(color: palette.creamBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: BorderSide(color: palette.orange, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: BorderSide(color: palette.error),
      ),
      labelStyle: TextStyle(color: palette.muted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: palette.ink,
        foregroundColor: palette.cream,
        minimumSize: const Size.fromHeight(52),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ).copyWith(overlayColor: interactionOverlay),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.ink,
        side: BorderSide(color: palette.creamBorder),
        minimumSize: const Size.fromHeight(48),
        shape: const StadiumBorder(),
      ).copyWith(overlayColor: interactionOverlay),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(overlayColor: interactionOverlay),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(overlayColor: interactionOverlay),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        overlayColor: interactionOverlay,
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? palette.ink
              : palette.card;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? palette.cream
              : palette.muted;
        }),
        side: WidgetStateProperty.resolveWith((states) {
          return BorderSide(
            color: states.contains(WidgetState.selected)
                ? palette.ink
                : palette.creamBorder,
          );
        }),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: palette.creamSoft,
      indicatorColor: palette.orange.withValues(alpha: 0.18),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        return TextStyle(
          color: states.contains(WidgetState.selected)
              ? palette.ink
              : palette.muted,
          fontSize: 11,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
        );
      }),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: palette.creamSoft,
      selectedColor: palette.orange.withValues(alpha: 0.18),
      side: BorderSide(color: palette.creamBorder),
      shape: const StadiumBorder(),
      labelStyle: TextStyle(color: palette.ink),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: palette.orange),
    dividerColor: palette.creamBorder,
    textTheme: TextTheme(
      headlineLarge: TextStyle(
        color: palette.ink,
        fontSize: 42,
        height: 1.04,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.4,
      ),
      headlineMedium: TextStyle(
        color: palette.ink,
        fontSize: 34,
        height: 1.08,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.1,
      ),
      titleLarge: TextStyle(
        color: palette.ink,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
      titleMedium: TextStyle(
        color: palette.ink,
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
      bodyMedium: TextStyle(color: palette.ink, height: 1.45),
      bodySmall: TextStyle(color: palette.muted, height: 1.4),
    ),
  );
}
