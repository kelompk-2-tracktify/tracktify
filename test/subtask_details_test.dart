import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tracktify/features/project/task_details_providers.dart';
import 'package:tracktify/core/models/member.dart';
import 'package:tracktify/core/models/task.dart';
import 'package:tracktify/features/project/project_repository.dart';
import 'package:tracktify/features/project/subtask_details.dart';
import 'package:tracktify/features/project/task_assignee.dart';

import 'task_details_test.dart' as details;

class AssignmentRepository extends details.TestProjects {
  final assignments = <String, TaskAssignee>{};
  final writes = <String>[];
  final searches = <String>[];
  final candidates = [details.member, details.admin];
  bool failAssignment = false;
  bool failAssignmentRead = false;
  int assignmentReads = 0;
  String? lastExpectedStatus;

  void setAssignment(String userId, bool required) {
    assignments[userId] = TaskAssignee(
      taskId: 't',
      projectId: details.id,
      userId: userId,
      fullName: candidates.firstWhere((m) => m.userId == userId).fullName,
      email: candidates.firstWhere((m) => m.userId == userId).email,
      isRequired: required,
    );
  }

  @override
  Future<List<TaskAssignee>> fetchTaskAssignees(
    String projectId,
    String taskId,
  ) async {
    expect(projectId, details.id);
    expect(taskId, 't');
    assignmentReads++;
    if (failAssignmentRead) throw StateError('Assignments unavailable');
    return assignments.values.toList();
  }

  @override
  Future<List<Member>> searchProjectMembersByEmail(
    String projectId,
    String query,
  ) async {
    searches.add(query);
    return candidates;
  }

  @override
  Future<void> assignMemberToSubtask(
    String projectId,
    String taskId,
    String userId,
  ) async {
    if (failAssignment) throw StateError('Assignment unavailable');
    writes.add('assign $userId');
    setAssignment(userId, true);
  }

  @override
  Future<void> removeSubtaskAssignee(
    String projectId,
    String taskId,
    String userId,
  ) async {
    writes.add('remove $userId');
    assignments.remove(userId);
  }

  @override
  Future<void> updateSubtaskDetails(
    Task original, {
    required String title,
    required String? description,
    required DateTime? dueDate,
  }) async {
    final editTitle = title != original.title;
    final editDescription = (description ?? '') != (original.description ?? '');
    final editDate = dueDate != original.dueDate;
    if (!editTitle && !editDescription && !editDate) return;
    final current = tasks.single;
    if (editTitle && current.title != original.title) {
      throw const SubtaskEditConflict();
    }
    writes.add('details');
    tasks[0] = Task(
      id: current.id,
      projectId: current.projectId,
      title: editTitle ? title : current.title,
      description: editDescription ? description : current.description,
      dueDate: editDate ? dueDate : current.dueDate,
      status: current.status,
    );
  }

  @override
  Future<void> updateSubtaskStatus(
    String projectId,
    String taskId,
    String status, {
    String? expectedStatus,
  }) async {
    lastExpectedStatus = expectedStatus;
    if (expectedStatus != null && expectedStatus != tasks.single.status) {
      throw const SubtaskEditConflict();
    }
    writes.add(status);
    final task = tasks.single;
    tasks[0] = Task(
      id: taskId,
      projectId: projectId,
      title: task.title,
      description: task.description,
      dueDate: task.dueDate,
      status: status,
    );
  }

  @override
  Future<void> joinSubtask(String projectId, String taskId) async {
    writes.add('join');
    setAssignment('m', false);
  }

  @override
  Future<void> leaveSubtask(String projectId, String taskId) async {
    writes.add('leave');
    assignments.remove('m');
  }
}

Finder inDetails(Finder finder) =>
    find.descendant(of: find.byType(SubtaskDetails), matching: finder);
Finder label(String text) => inDetails(find.text(text));

Future<void> edit(WidgetTester t, String field, String value) async {
  final hint = switch (field) {
    'Title' => 'Enter a subtask title',
    'Description' => 'Enter a subtask description',
    'Search members by email' => 'Search members by email...',
    _ => field,
  };
  final target = inDetails(find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.hintText == hint,
  ));
  await t.ensureVisible(target);
  await t.enterText(target, value);
  await t.pumpAndSettle();
}

Future<void> open(
  WidgetTester t,
  AssignmentRepository repo, {
  bool admin = true,
}) async {
  await details.open(t, repo, userId: admin ? 'a' : 'm');
  if (admin) await details.press(t, find.text('Edit'));
  await details.press(t, find.text('OAuth'));
}

Future<void> status(WidgetTester t) async {
  await details.press(t, find.byType(DropdownButtonFormField<String>));
  await details.press(t, find.text('In Progress').last);
}

void main() {
  testWidgets('Read-only subtask opens as a page and filters assigned members', (
    t,
  ) async {
    final repo = AssignmentRepository()
      ..setAssignment('a', true)
      ..setAssignment('m', true);
    await details.open(t, repo);
    await details.press(t, find.text('OAuth'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.widgetWithText(AppBar, 'Subtask Details'), findsOneWidget);
    expect(label('Title'), findsOneWidget);
    expect(label('Task Description'), findsOneWidget);
    expect(label('Due Date'), findsOneWidget);
    expect(label('Raka'), findsOneWidget);
    expect(label('Siti'), findsOneWidget);
    final search = inDetails(find.byWidgetPredicate(
      (widget) => widget is TextField &&
          widget.decoration?.hintText == 'Search assignees...',
    ));
    await t.enterText(search, 'siti');
    await t.pumpAndSettle();
    expect(label('Siti'), findsOneWidget);
    expect(label('Raka'), findsNothing);
    expect(repo.searches, isEmpty);
    await details.press(t, find.byTooltip('Back'));
    expect(find.byType(SubtaskDetails), findsNothing);
  });

  testWidgets('Admin subtask is read-only before Edit and after Done', (t) async {
    await details.open(t, AssignmentRepository());
    Future<void> checkReadOnly() async {
      await details.press(t, find.text('OAuth'));
      expect(find.byType(Scaffold), findsWidgets);
      expect(label('OAuth'), findsOneWidget);
      expect(label('No deadline'), findsOneWidget);
      expect(label('Status: Completed'), findsOneWidget);
      expect(inDetails(find.byType(TextField)), findsOneWidget);
      expect(label('Save Changes'), findsNothing);
      expect(label('Saya akan mengerjakan'), findsNothing);
      await details.press(t, find.byTooltip('Back'));
    }

    await checkReadOnly();
    await details.press(t, find.text('Edit'));
    await details.press(t, find.text('Done'));
    await checkReadOnly();
  });

  for (final role in ['Admin', 'Member']) {
    testWidgets(
      '$role list shows only available deadlines below titles on a narrow phone',
      (t) async {
        final repo = AssignmentRepository();
        final date = DateTime.utc(2030, 12, 25, 7, 30);
        repo.tasks.add(
          Task(
            id: 'dated',
            projectId: details.id,
            title: 'Review a long subtask title before delivery',
            dueDate: date,
          ),
        );
        await details.open(t, repo, userId: role == 'Admin' ? 'a' : 'm');
        t.view.physicalSize = const Size(320, 640);
        await t.pumpAndSettle();
        final title = find.text(repo.tasks.last.title);
        await t.dragUntilVisible(
          title,
          find.byType(ListView),
          const Offset(0, -100),
        );
        const formatted = '25 Dec 2030, 15:30 WITA';
        final datedRow = find.widgetWithText(InkWell, repo.tasks.last.title);
        final undatedRow = find.widgetWithText(InkWell, 'OAuth');
        expect(
          find.descendant(of: datedRow, matching: find.text(formatted)),
          findsOneWidget,
        );
        expect(
          t.getTopLeft(find.text(formatted)).dy,
          greaterThanOrEqualTo(t.getBottomLeft(title).dy),
        );
        final calendar = find.byIcon(Icons.calendar_today_outlined);
        expect(
          find.descendant(of: datedRow, matching: calendar),
          findsOneWidget,
        );
        expect(
          find.descendant(of: undatedRow, matching: calendar),
          findsNothing,
        );
        expect(find.text('No deadline'), findsNothing);
        expect(
          find.descendant(of: undatedRow, matching: find.text('Completed')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: datedRow, matching: find.text('To Do')),
          findsOneWidget,
        );
        await t.dragUntilVisible(
          find.text('2 members'),
          find.byType(ListView),
          const Offset(0, -100),
        );
        expect(find.text('2 members'), findsOneWidget);
        expect(repo.assignmentReads, 0);
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'Cancel subtask deletion keeps the task without opening details',
    (t) async {
      final repo = AssignmentRepository();
      await details.open(t, repo);
      await details.press(t, find.text('Edit'));
      await details.press(t, find.byTooltip('Delete subtask'));
      expect(find.text('Delete subtask?'), findsOneWidget);
      expect(
        find.byType(SubtaskDetails, skipOffstage: false),
        findsNothing,
      );
      await details.press(t, find.text('Cancel'));
      expect(find.text('Delete subtask?'), findsNothing);
      expect(
        find.byType(SubtaskDetails, skipOffstage: false),
        findsNothing,
      );
      expect(find.text('OAuth'), findsOneWidget);
      expect(repo.tasks.single.title, 'OAuth');
    },
  );

  testWidgets(
    'Admin validates details, sets and clears a deadline and updates status',
    (t) async {
      final repo = AssignmentRepository();
      await open(t, repo);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.widgetWithText(AppBar, 'Subtask Details'), findsOneWidget);
      expect(label('Assignees'), findsOneWidget);
      await edit(t, 'Title', '  ');
      await details.press(t, label('Save Changes'));
      expect(label('Enter a subtask title.'), findsOneWidget);
      await edit(t, 'Title', 'Review');
      expect(label('Enter a subtask title.'), findsNothing);
      await edit(t, 'Description', 'Check integration');
      await details.press(t, label('Select a due date and time'));
      await details.press(t, find.text('OK'));
      await details.press(t, find.text('OK'));
      await status(t);
      await details.press(t, label('Save Changes'));
      expect(repo.tasks.single.title, 'Review');
      expect(repo.tasks.single.description, 'Check integration');
      expect(repo.tasks.single.dueDate, isNotNull);
      expect(repo.tasks.single.status, TaskStatus.inProgress);
      await details.press(t, find.text('Review'));
      await details.press(t, find.byTooltip('Clear deadline'));
      await details.press(t, label('Save Changes'));
      expect(repo.tasks.single.dueDate, isNull);
    },
  );

  testWidgets('Changing date or time preserves the other field and cancel preserves the draft', (t) async {
    final repo = AssignmentRepository();
    repo.tasks[0] = Task(id: 't', projectId: details.id, title: 'OAuth',
        dueDate: DateTime.utc(2030, 12, 10, 1));
    await open(t, repo);
    final original = label('10 Dec 2030, 09:00 WITA');
    await details.press(t, original);
    await details.press(t, find.text('11'));
    await details.press(t, find.text('OK'));
    expect(t.widget<TimePickerDialog>(find.byType(TimePickerDialog)).initialTime,
        const TimeOfDay(hour: 9, minute: 0));
    await details.press(t, find.text('Cancel'));
    expect(original, findsOneWidget);
    await details.press(t, original);
    await details.press(t, find.text('11'));
    await details.press(t, find.text('OK'));
    await details.press(t, find.text('OK'));
    await details.press(t, label('11 Dec 2030, 09:00 WITA'));
    await details.press(t, find.text('OK'));
    await details.press(t, find.byIcon(Icons.keyboard_outlined));
    final fields = find.descendant(of: find.byType(TimePickerDialog), matching: find.byType(TextField));
    await t.enterText(fields.last, '30');
    await details.press(t, find.text('OK'));
    expect(label('11 Dec 2030, 09:30 WITA'), findsOneWidget);
    await details.press(t, label('Save Changes'));
    expect(repo.tasks.single.dueDate!.toUtc().toIso8601String(), '2030-12-11T01:30:00.000Z');
  });

  testWidgets('Back protects the draft and returns to Task Details in Edit Mode', (t) async {
    final repo = AssignmentRepository()..setAssignment('m', false);
    await open(t, repo);
    await edit(t, 'Title', 'Draft');
    await details.press(t, find.byTooltip('Remove assignee'));
    await details.press(t, find.byType(BackButton));
    await details.press(t, find.text('Keep editing'));
    expect(label('Draft'), findsOneWidget);
    await details.press(t, find.byType(BackButton));
    await details.press(t, find.text('Discard'));
    expect(find.text('Task Details'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(repo.writes, isEmpty);
    expect(repo.tasks.single.title, 'OAuth');
    expect(repo.assignments['m']!.isRequired, isFalse);
  });

  testWidgets('Admin searches regular members and saves only one assignment', (
    t,
  ) async {
    final repo = AssignmentRepository();
    await open(t, repo);
    await edit(t, 'Search members by email', 'si');
    expect(repo.searches, isEmpty);
    await edit(t, 'Search members by email', 'sit');
    expect(repo.searches, ['sit']);
    expect(label('Siti'), findsOneWidget);
    expect(label('siti@example.test'), findsOneWidget);
    expect(label('Raka'), findsNothing);
    await details.press(t, find.byTooltip('Add required assignee'));
    expect(find.byTooltip('Add required assignee'), findsNothing);
    expect(repo.writes, isEmpty);
    await details.press(t, label('Save Changes'));
    expect(repo.writes, ['assign m']);
    expect(repo.assignments['m']!.isRequired, isTrue);
  });

  testWidgets('Admin assigns two members and removes just one', (t) async {
    final repo = AssignmentRepository();
    repo.candidates.add(
      const Member(
        projectId: details.id,
        userId: 'b',
        role: 'member',
        fullName: 'Budi',
        email: 'budi@example.test',
      ),
    );
    await open(t, repo);
    await edit(t, 'Search members by email', 'example');
    await details.press(t, find.byTooltip('Add required assignee').first);
    await details.press(t, find.byTooltip('Add required assignee'));
    await details.press(t, label('Save Changes'));
    expect(repo.assignments.keys, unorderedEquals(['m', 'b']));
    await details.press(t, find.text('OAuth'));
    await details.press(
      t,
      find.descendant(
        of: find.widgetWithText(ListTile, 'Siti'),
        matching: find.byTooltip('Remove assignee'),
      ),
    );
    await details.press(t, label('Save Changes'));
    expect(repo.assignments.keys, ['b']);
    expect(repo.writes, ['assign m', 'assign b', 'remove m']);
  });

  testWidgets(
    'Admin keeps the conflicted draft until a confirmed reload succeeds',
    (t) async {
      final repo = AssignmentRepository();
      await open(t, repo);
      await edit(t, 'Title', 'My draft');
      await edit(t, 'Description', 'Local notes');
      await details.press(t, label('Select a due date and time'));
      await details.press(t, find.text('OK'));
      await details.press(t, find.text('OK'));
      await status(t);
      await edit(t, 'Search members by email', 'sit');
      await details.press(t, find.byTooltip('Add required assignee'));
      repo.tasks[0] = const Task(
        id: 't',
        projectId: details.id,
        title: 'Newer title',
        description: 'Server notes',
      );
      await details.press(t, label('Save Changes'));
      Finder save() => inDetails(find.widgetWithText(FilledButton, 'Save Changes'));
      void expectDraft() {
        expect(
          inDetails(find.textContaining('diubah oleh Admin lain')),
          findsOneWidget,
        );
        expect(label('My draft'), findsOneWidget);
        expect(label('Local notes'), findsOneWidget);
        expect(find.byTooltip('Clear deadline'), findsOneWidget);
        expect(
          t
              .state<FormFieldState<String>>(
                find.byType(DropdownButtonFormField<String>),
              )
              .value,
          TaskStatus.inProgress,
        );
        expect(label('Siti'), findsOneWidget);
        expect(label('Wajib'), findsOneWidget);
        expect(t.widget<FilledButton>(save()).onPressed, isNull);
      }

      expectDraft();
      expect(repo.assignmentReads, 1);
      await details.press(t, label('Muat Ulang Data Terbaru'));
      expect(
        find.text('Perubahan lokal yang belum disimpan akan dibuang.'),
        findsOneWidget,
      );
      await details.press(t, find.text('Batal'));
      expectDraft();
      expect(repo.assignmentReads, 1);
      repo.failAssignmentRead = true;
      await details.press(t, label('Muat Ulang Data Terbaru'));
      await details.press(t, find.text('Muat Ulang'));
      expect(
        inDetails(find.textContaining('Assignments unavailable')),
        findsOneWidget,
      );
      expectDraft();
      repo.failAssignmentRead = false;
      await details.press(t, label('Muat Ulang Data Terbaru'));
      await details.press(t, find.text('Muat Ulang'));
      expect(repo.assignmentReads, 3);
      expect(label('Newer title'), findsOneWidget);
      expect(label('Server notes'), findsOneWidget);
      expect(label('Select a due date and time'), findsOneWidget);
      expect(
        t
            .state<FormFieldState<String>>(
              find.byType(DropdownButtonFormField<String>),
            )
            .value,
        TaskStatus.todo,
      );
      expect(label('No assignees yet.'), findsOneWidget);
      expect(label('Muat Ulang Data Terbaru'), findsNothing);
      expect(t.widget<FilledButton>(save()).onPressed, isNotNull);
      expect(repo.writes, isEmpty);
      await edit(t, 'Title', 'Revised');
      await details.press(t, label('Save Changes'));
      expect(repo.tasks.single.title, 'Revised');
    },
  );

  testWidgets(
    'Voluntary assignments require explicit promotion and can be removed',
    (t) async {
      final repo = AssignmentRepository()..setAssignment('m', false);
      await open(t, repo);
      await details.press(t, label('Save Changes'));
      expect(repo.writes, isEmpty);
      await details.press(t, find.text('OAuth'));
      await details.press(t, label('Jadikan wajib'));
      expect(repo.assignments['m']!.isRequired, isFalse);
      await details.press(t, label('Save Changes'));
      expect(repo.assignments['m']!.isRequired, isTrue);
      await details.press(t, find.text('OAuth'));
      await details.press(t, find.byTooltip('Remove assignee'));
      await details.press(t, label('Save Changes'));
      expect(repo.writes, ['assign m', 'remove m']);
    },
  );

  testWidgets('Unassigned member sees read-only details, joins and can leave', (
    t,
  ) async {
    final repo = AssignmentRepository();
    await open(t, repo, admin: false);
    expect(label('OAuth'), findsOneWidget);
    expect(label('Status: Completed'), findsOneWidget);
    expect(inDetails(find.byType(TextField)), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    await details.press(t, label('Saya akan mengerjakan'));
    expect(label('Siti'), findsOneWidget);
    expect(label('Sukarela'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
    await details.press(t, label('Berhenti mengerjakan'));
    expect(label('No assignees yet.'), findsOneWidget);
    expect(label('Saya akan mengerjakan'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(repo.writes, ['join', 'leave']);
    expect(repo.assignments, isEmpty);
  });

  testWidgets(
    'Required member can update status and cannot cancel assignment',
    (t) async {
      final repo = AssignmentRepository()..setAssignment('m', true);
      await open(t, repo, admin: false);
      expect(label('Ditugaskan oleh Admin'), findsOneWidget);
      expect(label('Berhenti mengerjakan'), findsNothing);
      expect(find.byTooltip('Remove assignee'), findsNothing);
      await status(t);
      expect(repo.lastExpectedStatus, TaskStatus.completed);
      expect(repo.writes, [TaskStatus.inProgress]);
      expect(repo.assignments['m']!.isRequired, isTrue);
    },
  );

  testWidgets('Open member dialog follows project and assignment changes', (
    t,
  ) async {
    final repo = AssignmentRepository();
    await open(t, repo, admin: false);
    final container = ProviderScope.containerOf(
      t.element(find.byType(SubtaskDetails)),
    );
    Future<void> refresh() async {
      container.invalidate(taskDetailsProvider(details.id));
      await t.pump();
      await t.pumpAndSettle();
    }

    final deadline = DateTime.utc(2030, 12, 25, 7, 30);
    repo.tasks[0] = Task(
      id: 't',
      projectId: details.id,
      title: 'Review',
      description: 'Latest notes',
      dueDate: deadline,
      status: TaskStatus.todo,
    );
    repo.setAssignment('m', false);
    await refresh();
    expect(label('Review'), findsOneWidget);
    const formatted = '25 Dec 2030, 15:30 WITA';
    expect(label('$formatted'), findsOneWidget);
    expect(label('Latest notes'), findsOneWidget);
    expect(label('Sukarela'), findsOneWidget);
    expect(label('Berhenti mengerjakan'), findsOneWidget);
    expect(
      t
          .state<FormFieldState<String>>(
            find.byType(DropdownButtonFormField<String>),
          )
          .value,
      TaskStatus.todo,
    );

    repo.setAssignment('m', true);
    await refresh();
    expect(label('Wajib'), findsOneWidget);
    expect(label('Berhenti mengerjakan'), findsNothing);
    expect(label('Ditugaskan oleh Admin'), findsOneWidget);

    repo.assignments.clear();
    await refresh();
    expect(label('Siti'), findsNothing);
    expect(label('Status: To Do'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(label('Saya akan mengerjakan'), findsOneWidget);

    repo.members.remove(details.member);
    await refresh();
    expect(
      label('Subtask unavailable or project access revoked.'),
      findsOneWidget,
    );
    expect(label('Review'), findsNothing);
    expect(label('Saya akan mengerjakan'), findsNothing);
  });

  testWidgets('Stale member status reloads the latest value before retry', (
    t,
  ) async {
    final repo = AssignmentRepository()..setAssignment('m', false);
    await open(t, repo, admin: false);
    repo.tasks[0] = const Task(
      id: 't',
      projectId: details.id,
      title: 'Updated',
      status: TaskStatus.cancelled,
    );
    await status(t);
    expect(repo.lastExpectedStatus, TaskStatus.completed);
    expect(repo.writes, isEmpty);
    expect(repo.tasks.single.status, TaskStatus.cancelled);
    expect(
      inDetails(find.textContaining('Status sudah berubah')),
      findsOneWidget,
    );
    expect(label('Updated'), findsOneWidget);
    expect(
      t
          .state<FormFieldState<String>>(
            find.byType(DropdownButtonFormField<String>),
          )
          .value,
      TaskStatus.cancelled,
    );
    await status(t);
    expect(repo.lastExpectedStatus, TaskStatus.cancelled);
    expect(repo.writes, [TaskStatus.inProgress]);
  });

  testWidgets(
    'Partial save displays the failed action and reloads persisted data',
    (t) async {
      final repo = AssignmentRepository()
        ..setAssignment('m', false)
        ..failAssignment = true;
      await open(t, repo);
      await edit(t, 'Title', 'Saved title');
      await details.press(t, label('Jadikan wajib'));
      await details.press(t, label('Save Changes'));
      expect(
        inDetails(find.textContaining('Could not assign a member')),
        findsOneWidget,
      );
      expect(repo.assignmentReads, 2);
      expect(label('Saved title'), findsOneWidget);
      expect(label('Sukarela'), findsOneWidget);
      repo.failAssignment = false;
      await details.press(t, label('Jadikan wajib'));
      await details.press(t, label('Save Changes'));
      expect(repo.writes, ['details', 'assign m']);
    },
  );
}
