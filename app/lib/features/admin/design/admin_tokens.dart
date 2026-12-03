import 'package:flutter/material.dart';

/// Layout + status-colour tokens. Every admin widget reads from here (or from
/// Theme.of(context)); no admin widget hard-codes sizes or colours.
@immutable
class AdminTokens extends ThemeExtension<AdminTokens> {
  const AdminTokens({
    this.pagePadding = 24,
    this.gap = 16,
    this.cardRadius = 12,
    this.sidebarWidth = 220,
    this.success = const Color(0xFF2E7D32),
    this.warning = const Color(0xFFED6C02),
    this.danger = const Color(0xFFC62828),
  });

  final double pagePadding, gap, cardRadius, sidebarWidth;
  final Color success, warning, danger;

  static const fallback = AdminTokens();

  @override
  AdminTokens copyWith({
    double? pagePadding,
    double? gap,
    double? cardRadius,
    double? sidebarWidth,
    Color? success,
    Color? warning,
    Color? danger,
  }) =>
      AdminTokens(
        pagePadding: pagePadding ?? this.pagePadding,
        gap: gap ?? this.gap,
        cardRadius: cardRadius ?? this.cardRadius,
        sidebarWidth: sidebarWidth ?? this.sidebarWidth,
        success: success ?? this.success,
        warning: warning ?? this.warning,
        danger: danger ?? this.danger,
      );

  @override
  AdminTokens lerp(ThemeExtension<AdminTokens>? other, double t) => this;
}

extension AdminThemeX on BuildContext {
  /// Never null: falls back to defaults if a theme forgot to register tokens,
  /// so switching/adding designs can't crash a screen.
  AdminTokens get tokens => Theme.of(this).extension<AdminTokens>() ?? AdminTokens.fallback;
}
