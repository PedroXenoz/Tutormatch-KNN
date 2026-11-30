import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/widgets/smooth_wheel_scroll_controller.dart';

void main() {
  testWidgets('mouse wheel scroll animates to its target', (tester) async {
    final controller = SmoothWheelScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: SingleChildScrollView(
          controller: controller,
          child: const SizedBox(height: 1600),
        ),
      ),
    );

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final scrollPosition = tester.getCenter(find.byType(SingleChildScrollView));
    await tester.sendEventToBinding(pointer.hover(scrollPosition));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));

    expect(controller.offset, greaterThan(0));
    expect(controller.offset, lessThan(120));

    await tester.pump(const Duration(milliseconds: 120));
    expect(controller.offset, closeTo(120, 1));
  });
}
