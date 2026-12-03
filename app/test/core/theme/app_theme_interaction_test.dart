import 'package:app/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('buttons and tappable sections have subtle interaction feedback', () {
    final theme = buildAppTheme();
    final buttonOverlay = theme.filledButtonTheme.style!.overlayColor!;
    final hoverColor = AppColors.orange.withValues(alpha: 0.08);
    final pressedColor = AppColors.orange.withValues(alpha: 0.14);

    expect(buttonOverlay.resolve({WidgetState.hovered}), hoverColor);
    expect(buttonOverlay.resolve({WidgetState.pressed}), pressedColor);
    expect(buttonOverlay.resolve({WidgetState.disabled}), Colors.transparent);
    expect(theme.hoverColor, hoverColor);
    expect(theme.splashColor, pressedColor);
  });
}
