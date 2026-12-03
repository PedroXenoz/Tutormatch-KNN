import 'package:app/features/auth/auth_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('registration rejects digits in every name field', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SignupScreen())),
    );
    await tester.pumpAndSettle();

    const invalidNames = ['Alex1', 'Jo2', 'Smith3'];
    for (var index = 0; index < invalidNames.length; index++) {
      final field = find.byType(TextFormField).at(index);
      await tester.ensureVisible(field);
      await tester.enterText(field, invalidNames[index]);
    }

    final continueButton = find.text('Continue');
    await tester.ensureVisible(continueButton);
    await tester.tap(continueButton);
    await tester.pumpAndSettle();

    expect(find.text('Names cannot contain numbers.'), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('registration actions fit a phone-width viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SignupScreen())),
    );
    await tester.pumpAndSettle();

    final continueButton = find.widgetWithText(FilledButton, 'Continue');
    expect(tester.getSize(continueButton).width, lessThanOrEqualTo(312));
    expect(tester.takeException(), isNull);
  });

  testWidgets('signup password strength suggestions update as it is typed', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SignupScreen())),
    );
    await tester.pumpAndSettle();

    expect(find.text('example@gmail.com'), findsOneWidget);
    final passwordField = find.ancestor(
      of: find.text('Password'),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(passwordField, 'Password123');
    await tester.pumpAndSettle();

    expect(find.textContaining('add a special character'), findsOneWidget);
    expect(find.text('Password strength: Good'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invalid signup reveals the first invalid field', (tester) async {
    tester.view.physicalSize = const Size(360, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SignupScreen())),
    );
    await tester.pumpAndSettle();

    final firstNameField = find.ancestor(
      of: find.text('First name'),
      matching: find.byType(TextFormField),
    );
    final continueButton = find.widgetWithText(FilledButton, 'Continue');
    await tester.ensureVisible(continueButton);
    await tester.tap(continueButton);
    await tester.pumpAndSettle();

    expect(tester.getRect(firstNameField).bottom, lessThanOrEqualTo(500));
    expect(tester.takeException(), isNull);
  });

  testWidgets('recovery questions already selected are disabled', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SignupScreen())),
    );
    await tester.pumpAndSettle();

    Future<void> enterField(String label, String value) async {
      final field = find.ancestor(
        of: find.text(label),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(field, value);
    }

    await enterField('First name', 'Alex');
    await enterField('Last name', 'Smith');
    await enterField('Email', 'alex@example.test');
    await enterField('Password', 'Password123');
    await enterField('Confirm password', 'Password123');
    final terms = find.byType(CheckboxListTile).first;
    await tester.ensureVisible(terms);
    await tester.tap(terms);
    await tester.pumpAndSettle();

    var continueButton = find.widgetWithText(FilledButton, 'Continue');
    await tester.ensureVisible(continueButton);
    await tester.tap(continueButton);
    await tester.pumpAndSettle();

    final birthdateField = find.ancestor(
      of: find.text('Birthdate'),
      matching: find.byType(TextFormField),
    );
    await tester.ensureVisible(birthdateField);
    await tester.tap(birthdateField);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await enterField('A little about you', 'I enjoy learning math.');

    final barangayField = find.ancestor(
      of: find.text('Barangay'),
      matching: find.byType(DropdownButtonFormField<String>),
    );
    final barangayDropdown = tester.widget<DropdownButton<String>>(
      find.descendant(
        of: barangayField,
        matching: find.byType(DropdownButton<String>),
      ),
    );
    final barangayValues = barangayDropdown.items!
        .map((item) => item.value)
        .toList();
    expect(barangayValues, hasLength(14));
    expect(barangayValues, contains('Del Pilar'));
    expect(find.text('Cabadbaran City, Agusan del Norte'), findsOneWidget);

    await tester.ensureVisible(barangayField);
    await tester.tap(barangayField);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Del Pilar').last);
    await tester.pumpAndSettle();

    continueButton = find.widgetWithText(FilledButton, 'Continue');
    await tester.ensureVisible(continueButton);
    await tester.tap(continueButton);
    await tester.pumpAndSettle();

    final questionFields = find.byWidgetPredicate(
      (widget) => widget is DropdownButtonFormField<String>,
    );
    final firstQuestion = tester.widget<DropdownButton<String>>(
      find.descendant(
        of: questionFields.first,
        matching: find.byType(DropdownButton<String>),
      ),
    );
    final usedQuestion = firstQuestion.items!.firstWhere(
      (item) => item.value == 'first_pet',
    );

    expect(usedQuestion.enabled, isFalse);
    expect((usedQuestion.child as Text).data, contains('Already used'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'role cards stretch and stack with tutor below student on phone',
    (tester) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: SignupScreen())),
      );
      await tester.pumpAndSettle();

      final studentCard = find.ancestor(
        of: find.text('Find a tutor'),
        matching: find.byType(AnimatedContainer),
      );
      final tutorCard = find.ancestor(
        of: find.text('Find students'),
        matching: find.byType(AnimatedContainer),
      );
      final studentRect = tester.getRect(studentCard.first);
      final tutorRect = tester.getRect(tutorCard.first);

      expect(studentRect.width, greaterThan(250));
      expect(tutorRect.width, closeTo(studentRect.width, 1));
      expect(studentRect.bottom, lessThanOrEqualTo(tutorRect.top));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('role cards align side by side at 412px phone width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SignupScreen())),
    );
    await tester.pumpAndSettle();

    final studentCard = find
        .ancestor(
          of: find.text('Find a tutor'),
          matching: find.byType(AnimatedContainer),
        )
        .first;
    final tutorCard = find
        .ancestor(
          of: find.text('Find students'),
          matching: find.byType(AnimatedContainer),
        )
        .first;
    final studentRect = tester.getRect(studentCard);
    final tutorRect = tester.getRect(tutorCard);

    expect(studentRect.width, greaterThan(100));
    expect(tutorRect.width, closeTo(studentRect.width, 1));
    expect(studentRect.right, lessThanOrEqualTo(tutorRect.left));
    expect(studentRect.top, closeTo(tutorRect.top, 1));
    expect(tester.takeException(), isNull);
  });
}
