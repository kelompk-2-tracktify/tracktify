import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tracktify/app/router.dart';
import 'package:tracktify/core/models/join_request.dart';
import 'package:tracktify/core/models/member.dart';
import 'package:tracktify/core/models/project.dart';
import 'package:tracktify/core/models/task.dart';
import 'package:tracktify/core/widgets/progress_ring.dart';
import 'package:tracktify/features/auth/auth_repository.dart';
import 'package:tracktify/features/project/manage_task_screen.dart';
import 'package:tracktify/features/project/project_repository.dart';
import 'package:tracktify/features/project/subtask_form_page.dart';
import 'package:tracktify/features/project/task_details_providers.dart';
import 'package:tracktify/features/project/task_details_screen.dart';
import 'package:tracktify/features/task_list/task_list_providers.dart';

const id = 'dcd8c601-2892-430e-9e83-45e43c0c490d';
const admin = Member(
  projectId: id,
  userId: 'a',
  role: 'admin',
  fullName: 'Raka',
);
const member = Member(
  projectId: id,
  userId: 'm',
  role: 'member',
  fullName: 'Siti',
  email: 'siti@example.test',
);

class TestProjects extends Fake implements ProjectRepository {
  final members = [admin, member];
  final tasks = [
    const Task(id: 't', projectId: id, title: 'OAuth', status: 'completed'),
  ];
  final requests = [
    for (final name in ['Budi', 'Ayu'])
      JoinRequest(
        id: name,
        projectId: id,
        userId: name,
        status: 'pending',
        fullName: name,
        email: '$name@example.test',
      ),
  ];
  String name = 'Integrasi Google';
  String status = 'in_progress';
  DateTime? dueDate;
  bool deleted = false;
  int requestReads = 0;
  int reads = 0;
  Completer<void>? approval;
  int approvalCalls = 0;
  String activeUserId = admin.userId;
  final leaveRequests = <String>[];
  final assignedOnCreate = <String>[];
  Completer<void>? leaving;

  Project get project => Project(
    id: id,
    name: name,
    inviteCode: 'ABC123',
    dueDate: dueDate,
    status: status,
    tasks: List.of(tasks),
    members: List.of(members),
  );

  @override
  Future<Project?> fetchProject(String projectId) async {
    reads++;
    return deleted || projectId != id ? null : project;
  }

  @override
  Future<List<Project>> fetchMyProjects() async =>
      !deleted && members.any((m) => m.userId == activeUserId) ? [project] : [];

  @override
  Future<void> leaveProject(String projectId) async {
    leaveRequests.add(projectId);
    await leaving?.future;
    members.removeWhere((m) => m.userId == activeUserId && m.role == 'member');
  }

  @override
  Future<List<JoinRequest>> pendingRequests(String projectId) async {
    requestReads++;
    return List.of(requests);
  }

  @override
  Future<void> addSubtask(
    String projectId,
    String title, {
    String? description,
    DateTime? dueDate,
    List<String> assigneeIds = const [],
  }) async {
    assignedOnCreate.addAll(assigneeIds);
    tasks.add(
      Task(
        id: 'new',
        projectId: projectId,
        title: title,
        description: description,
        dueDate: dueDate,
      ),
    );
  }

  @override
  Future<void> deleteSubtask(String projectId, String id) async =>
      tasks.removeWhere((t) => t.id == id && t.projectId == projectId);
  @override
  Future<void> deleteProject(String projectId) async {
    expect(projectId, id);
    deleted = true;
  }

  @override
  Future<void> removeMember(String projectId, String userId) async => members
      .removeWhere((m) => m.projectId == projectId && m.userId == userId);
  @override
  Future<void> approveRequest(String requestId) async {
    approvalCalls++;
    await approval?.future;
    final request = requests.singleWhere((r) => r.id == requestId);
    members.add(
      Member(
        projectId: id,
        userId: request.userId,
        role: 'member',
        fullName: request.fullName,
      ),
    );
    requests.remove(request);
  }

  @override
  Future<void> declineRequest(String projectId, String requestId) async =>
      requests.removeWhere(
        (r) => r.id == requestId && r.projectId == projectId,
      );
  @override
  Future<void> updateProject(
    String projectId, {
    required String name,
    required String description,
    required DateTime? dueDate,
    required String status,
  }) async {
    expect(projectId, id);
    this.name = name;
    this.status = status;
    this.dueDate = dueDate;
  }
}

Future<void> open(
  WidgetTester tester,
  TestProjects repo, {
  String userId = 'a',
  String projectId = id,
}) async {
  repo.activeUserId = userId;
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 800);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    initialLocation: '/project/$projectId',
    routes: [buildMainShellRoute()],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        projectRepositoryProvider.overrideWithValue(repo),

        // Gunakan repository palsu agar pengujian tidak membutuhkan Supabase.
        projectsProvider.overrideWith((ref) async => repo.fetchMyProjects()),

        currentUserProvider.overrideWith(
          (_) => Stream.value(
            User(
              id: userId,
              appMetadata: {},
              userMetadata: {},
              aud: 'authenticated',
              createdAt: '',
            ),
          ),
        ),
        projectChangesProvider.overrideWith((_, _) {}),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester t, Finder finder) async {
  await Scrollable.ensureVisible(t.element(finder), alignment: 0.5);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

void main() {
  final leaveButton = find.widgetWithText(FilledButton, 'Leave Project');
  final confirmLeave = find.descendant(
    of: find.byType(AlertDialog),
    matching: leaveButton,
  );

  testWidgets(
    'Member cancels leaving, then confirms once and returns to the refreshed list',
    (t) async {
      final repo = TestProjects()..leaving = Completer<void>();
      await open(t, repo, userId: member.userId);
      final container = ProviderScope.containerOf(
        t.element(find.byType(TaskDetailsScreen)),
      );
      final list = container.listen(projectsProvider, (_, _) {});
      final detail = container.listen(taskDetailsProvider(id), (_, _) {});
      addTearDown(list.close);
      addTearDown(detail.close);
      expect(await container.read(projectsProvider.future), hasLength(1));
      await press(t, leaveButton);
      expect(
        find.textContaining(
          'your membership and all of your subtask assignments',
        ),
        findsOneWidget,
      );
      await press(t, find.text('Cancel'));
      expect(repo.leaveRequests, isEmpty);
      expect(repo.members, contains(member));
      expect(find.byType(TaskDetailsScreen), findsOneWidget);

      await press(t, leaveButton);
      await t.tap(confirmLeave);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(t.widget<FilledButton>(leaveButton).onPressed, isNull);
      await t.tap(leaveButton);
      expect(repo.leaveRequests, [id]);
      repo.leaving!.complete();
      await t.pumpAndSettle();
      expect(find.text('Task List'), findsOneWidget);
      expect(await container.read(projectsProvider.future), isEmpty);
      expect(await container.read(taskDetailsProvider(id).future), isNull);
      expect(repo.members, [admin]);
    },
  );

  testWidgets(
    'Failed leave keeps the member on the project with a retryable action',
    (t) async {
      final repo = TestProjects()..leaving = Completer<void>();
      await open(t, repo, userId: member.userId);
      await press(t, leaveButton);
      await t.tap(confirmLeave);
      await t.pump();
      repo.leaving!.completeError(StateError('Unavailable'));
      await t.pumpAndSettle();
      expect(
        find.textContaining('Could not leave the project'),
        findsOneWidget,
      );
      expect(find.byType(TaskDetailsScreen), findsOneWidget);
      expect(find.text('OAuth'), findsOneWidget);
      expect(t.widget<FilledButton>(leaveButton).onPressed, isNotNull);
      expect(repo.members, contains(member));
      expect(repo.leaveRequests, [id]);
    },
  );

  testWidgets('Admin management controls follow Edit and Done', (t) async {
    final repo = TestProjects();
    await open(t, repo);
    final controls = [
      find.text('Edit Project'),
      find.text('Delete All'),
      find.widgetWithText(FilledButton, 'Add'),
      find.byTooltip('Delete subtask'),
      find.byTooltip('Remove member'),
      find.text('Join Requests'),
      find.text('Approve'),
      find.text('Decline'),
    ];
    void expectViewMode() {
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Done'), findsNothing);
      expect(find.text('OAuth'), findsOneWidget);
      for (final control in controls) {
        expect(control, findsNothing);
      }
    }

    expectViewMode();
    expect(repo.requestReads, 0);
    await press(t, find.text('Edit'));
    await t.drag(find.byType(ListView), const Offset(0, -1000));
    await t.pumpAndSettle();
    expect(find.text('Approve').last.hitTestable(), findsOneWidget);
    await press(t, find.text('Done'));
    expectViewMode();
  });

  testWidgets(
    'Admin has no Leave Project button at the bottom of task details',
    (t) async {
      await open(t, TestProjects());
      await press(t, find.text('Edit'));
      await t.drag(find.byType(ListView), const Offset(0, -1200));
      await t.pumpAndSettle();
      expect(find.text('Approve').last.hitTestable(), findsOneWidget);
      expect(leaveButton, findsNothing);
    },
  );

  testWidgets(
    'An in-flight approval disables decisions and a failure leaves the request pending',
    (t) async {
      final repo = TestProjects()..approval = Completer<void>();
      await open(t, repo);
      await press(t, find.text('Edit'));
      await t.drag(find.byType(ListView), const Offset(0, -550));
      await t.pumpAndSettle();
      final approve = find.text('Approve').first;
      await Scrollable.ensureVisible(t.element(approve), alignment: 0.5);
      await t.pumpAndSettle();
      await t.tap(approve);
      await t.pump();
      final button = t.widget<FilledButton>(
        find.ancestor(of: approve, matching: find.byType(FilledButton)),
      );
      expect(button.onPressed, isNull);
      expect(repo.approvalCalls, 1);
      repo.approval!.completeError(StateError('Unavailable'));
      await t.pumpAndSettle();
      expect(find.text('2 pending'), findsOneWidget);
      expect(repo.members.length, 2);
    },
  );

  testWidgets(
    'Admin opens detail, copies the real code, cancels and confirms delete',
    (t) async {
      final repo = TestProjects();
      String? copied;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await open(t, repo);
      await press(t, find.text('Edit'));
      expect(find.text('Integrasi Google'), findsOneWidget);
      await press(t, find.text('Copy Code'));
      expect(copied, 'ABC123');
      await press(t, find.text('Delete All'));
      await press(t, find.text('Cancel'));
      expect(repo.deleted, isFalse);
      await press(t, find.text('Delete All'));
      await press(t, find.text('Delete'));
      expect(find.text('Task List'), findsOneWidget);
      expect(repo.deleted, isTrue);
    },
  );

  testWidgets(
    'Add validates title, refreshes list progress and delete requires confirmation',
    (t) async {
      final repo = TestProjects();
      await open(t, repo);
      await press(t, find.text('Edit'));
      final container = ProviderScope.containerOf(
        t.element(find.byType(TaskDetailsScreen)),
      );
      final list = container.listen(projectsProvider, (_, _) {});
      addTearDown(list.close);
      expect(
        (await container.read(projectsProvider.future)).single.progress,
        1,
      );
      await press(t, find.widgetWithText(FilledButton, 'Add'));
      expect(find.byType(SubtaskFormPage), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Description'), findsOneWidget);
      expect(find.text('Due Date'), findsOneWidget);
      expect(find.text('Task Assignee'), findsOneWidget);
      final titleField = find.byWidgetPredicate((widget) =>
          widget is TextField && widget.decoration?.hintText == 'Enter a subtask title');
      await t.enterText(titleField, '   ');
      await press(t, find.text('Save Subtask'));
      expect(find.text('Enter a subtask title.'), findsOneWidget);
      await t.enterText(titleField, '  New task  ');
      await t.enterText(find.byWidgetPredicate((widget) =>
          widget is TextField && widget.decoration?.hintText == 'Enter a subtask description (optional)'), 'Notes');
      await t.enterText(
        find.byWidgetPredicate((widget) =>
            widget is TextField && widget.decoration?.hintText == 'Search member by name or email...'),
        'siti',
      );
      await press(t, find.byIcon(Icons.person_add_outlined));
      await press(t, find.text('Select a due date and time'));
      await press(t, find.text('OK'));
      await press(t, find.text('OK'));
      await press(t, find.text('Save Subtask'));
      expect(find.text('New task'), findsOneWidget);
      expect(repo.assignedOnCreate, ['m']);
      expect(repo.tasks.last.description, 'Notes');
      expect(repo.tasks.last.dueDate, isNotNull);
      expect(find.text('To Do'), findsOneWidget);
      expect(
        (await container.read(projectsProvider.future)).single.progress,
        0.5,
      );
      await press(t, find.byTooltip('Delete subtask').last);
      await press(t, find.text('Delete'));
      expect(find.text('New task'), findsNothing);
      expect(
        (await container.read(projectsProvider.future)).single.progress,
        1,
      );
      // Exercise the existing Home filter row at the wider phone size.
      t.view.physicalSize = const Size(412, 840);
      await t.pumpAndSettle();
      await press(t, find.byType(BackButton));
      expect(find.text('Task List'), findsOneWidget);
      expect(t.widget<ProgressRing>(find.byType(ProgressRing)).value, 1);
      await press(t, find.text('Integrasi Google'));
      expect(find.text('Task Details'), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
    },
  );

  testWidgets('Admin removes a member and decides pending requests', (t) async {
    final repo = TestProjects();
    await open(t, repo);
    await press(t, find.text('Edit'));
    expect(find.byTooltip('Remove member'), findsOneWidget);
    await press(t, find.byTooltip('Remove member'));
    await press(t, find.text('Remove'));
    expect(repo.members, hasLength(1));
    expect(find.text('Siti'), findsNothing);
    expect(find.text('Raka'), findsOneWidget);
    expect(repo.tasks.single.title, 'OAuth');
    await press(t, find.text('Approve').first);
    expect(find.text('1 pending'), findsOneWidget);
    expect(repo.members.last.userId, 'Budi');
    await press(t, find.text('Decline'));
    expect(find.text('No pending requests.'), findsOneWidget);
  });

  testWidgets('Edit reuses Manage Task, prefills and saves back to detail', (
    t,
  ) async {
    final repo = TestProjects()..dueDate = DateTime.utc(2030, 12, 10, 7, 30);
    await open(t, repo);
    await press(t, find.text('Edit'));
    await press(t, find.text('Edit Project'));
    expect(find.byType(ManageTaskScreen), findsOneWidget);
    expect(find.text('Integrasi Google'), findsOneWidget);
    await press(t, find.text('10 Dec 2030, 15:30 WITA'));
    await press(t, find.text('11'));
    await press(t, find.text('OK'));
    await press(t, find.text('OK'));
    expect(find.text('11 Dec 2030, 15:30 WITA'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'Renamed');
    await press(t, find.text('Save Changes'));
    expect(find.byType(TaskDetailsScreen), findsOneWidget);
    expect(find.text('Renamed'), findsOneWidget);
    expect(find.text('Deadline: 11 Dec 2030, 15:30 WITA'), findsOneWidget);
    expect(repo.dueDate!.toUtc().toIso8601String(), '2030-12-11T07:30:00.000Z');
    expect(repo.tasks.length, 1);
  });

  for (final scenario in ['member', 'not a member', 'missing', 'invalid']) {
    testWidgets('Direct link as $scenario does not load pending requests', (
      t,
    ) async {
      final repo = TestProjects()..deleted = scenario == 'missing';
      await open(
        t,
        repo,
        userId: scenario == 'member' ? 'm' : 'outsider',
        projectId: scenario == 'invalid' ? 'bad' : id,
      );
      expect(repo.requestReads, 0);
      expect(find.text('Join Requests'), findsNothing);
      expect(find.text('Edit'), findsNothing);
      expect(find.byTooltip('Remove member'), findsNothing);
      if (scenario == 'member') expect(find.text('OAuth'), findsOneWidget);
      if (scenario == 'invalid') {
        expect(repo.reads, 0);
        expect(find.text('Invalid project ID.'), findsOneWidget);
      }
      if (scenario == 'missing' || scenario == 'not a member') {
        expect(
          find.text('Project not found or access denied.'),
          findsOneWidget,
        );
      }
    });
  }
}
