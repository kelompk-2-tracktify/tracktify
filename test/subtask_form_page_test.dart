import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracktify/features/project/manage_task_screen.dart';
import 'package:tracktify/features/project/subtask_form_page.dart';

void main() {
  testWidgets('Manage Task opens a subtask page and keeps drafts on return', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: ManageTaskScreen())),
    );

    Future<void> openForm() async {
      final add = find.widgetWithText(FilledButton, 'Add');
      await Scrollable.ensureVisible(tester.element(add));
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
    }

    await openForm();
    expect(find.byType(SubtaskFormPage), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Description'), findsOneWidget);
    expect(find.text('Task Assignee'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('0 items'), findsOneWidget);

    await openForm();
    await tester.enterText(
      find.byWidgetPredicate((widget) =>
          widget is TextField && widget.decoration?.hintText == 'Enter a subtask title'),
      'Prepare UI',
    );
    final submit = find.text('Save Subtask');
    await Scrollable.ensureVisible(tester.element(submit));
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('1 item'), findsOneWidget);
    expect(find.text('Prepare UI'), findsOneWidget);
  });
}
