import 'package:app/core/theme/app_theme.dart';
import 'package:app/core/widgets/app_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('sign-out dialog keeps its actions in one row on mobile', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(432, 288);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(brightness: Brightness.dark),
          home: const Scaffold(body: Center(child: AppSignOutButton())),
        ),
      ),
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AppSignOutButton),
        matching: find.byType(OutlinedButton),
      ),
    );
    await tester.pumpAndSettle();

    final cancel = tester.getRect(find.widgetWithText(TextButton, 'Cancel'));
    final signOut = tester.getRect(
      find.widgetWithText(FilledButton, 'Sign out'),
    );
    expect((cancel.center.dy - signOut.center.dy).abs(), lessThan(2));
    expect(cancel.right, lessThanOrEqualTo(signOut.left));
    expect(tester.takeException(), isNull);
  });
}
