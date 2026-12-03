import 'package:flutter/material.dart';
import 'admin_tokens.dart';

class AdminDesign {
  const AdminDesign(this.id, this.name, this.theme);
  final String id;
  final String name;
  final ThemeData theme;
}

ThemeData _build({
  required Color seed,
  required Brightness brightness,
  required AdminTokens tokens,
  Color? scaffold,
}) {
  final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scaffold,
    extensions: [tokens],
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(tokens.cardRadius / 1.5)),
      isDense: true,
    ),
  );
}

/// ADD A NEW DESIGN = add one entry to this list. Nothing else changes.
final List<AdminDesign> adminDesigns = [
  // 1. Minimal: neutral, flat, compact (default)
  AdminDesign(
    'minimal',
    'Minimal',
    _build(
      seed: const Color(0xFF455A64),
      brightness: Brightness.light,
      scaffold: const Color(0xFFF7F8F9),
      tokens: const AdminTokens(pagePadding: 20, gap: 12, cardRadius: 8),
    ),
  ),
  // 2. Green & White: matches the Tutor Match AI user app
  AdminDesign(
    'green',
    'Green & White',
    _build(
      seed: const Color(0xFF2E7D32),
      brightness: Brightness.light,
      scaffold: Colors.white,
      tokens: const AdminTokens(pagePadding: 24, gap: 16, cardRadius: 14),
    ),
  ),
  // 3. Dark: low-glare for long moderation sessions
  AdminDesign(
    'dark',
    'Dark',
    _build(
      seed: const Color(0xFF66BB6A),
      brightness: Brightness.dark,
      tokens: const AdminTokens(
        pagePadding: 24,
        gap: 16,
        cardRadius: 12,
        success: Color(0xFF81C784),
        warning: Color(0xFFFFB74D),
        danger: Color(0xFFEF9A9A),
      ),
    ),
  ),
];
