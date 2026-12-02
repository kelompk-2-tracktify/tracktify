import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracktify/core/widgets/deadline_picker.dart';

void main() {
  testWidgets('Time picker offers AM and PM on a 24-hour format device', (
    tester,
  ) async {
    final previous = DateTime.utc(2030, 12, 10, 1); // 09:00 WITA
    DateTime? selected;

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  selected = await pickDeadline(context, previous),
              child: const Text('Pick deadline'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Pick deadline'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final dialog = find.byType(TimePickerDialog);
    expect(dialog, findsOneWidget);
    expect(
      MediaQuery.of(tester.element(dialog)).alwaysUse24HourFormat,
      isFalse,
    );
    expect(find.text('Select time (WITA)'), findsOneWidget);
    expect(find.text('AM'), findsOneWidget);
    expect(find.text('PM'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
    expect(find.text('00'), findsOneWidget);

    await tester.tap(find.text('PM'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(selected?.toUtc(), DateTime.utc(2030, 12, 10, 13));
  });
}
