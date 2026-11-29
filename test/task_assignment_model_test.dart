import 'package:flutter_test/flutter_test.dart';
import 'package:tracktify/core/models/task.dart';
import 'package:tracktify/features/project/task_assignee.dart';

void main() {
  const task = {
    'id': 'task-1',
    'project_id': 'project-1',
    'title': 'Review',
    'status': TaskStatus.inProgress,
  };

  test('Task reads a date-only deadline', () {
    final parsed = Task.fromJson({...task, 'due_date': '2026-12-05'});
    expect(parsed.dueDate, DateTime(2026, 12, 5));
    expect(parsed.status, TaskStatus.inProgress);
  });

  test('Task accepts absent and null deadlines', () {
    expect(Task.fromJson(task).dueDate, isNull);
    expect(Task.fromJson({...task, 'due_date': null}).dueDate, isNull);
  });

  test('Task writes a calendar date or explicit null', () {
    final dated = Task(
      id: 't',
      projectId: 'p',
      title: 'Review',
      dueDate: DateTime(2026, 2, 3, 18, 45),
    );
    expect(dated.toInsertJson()['due_date'], '2026-02-03');
    expect(Task.fromJson(task).toInsertJson(), containsPair('due_date', null));
  });

  const assignment = {
    'task_id': 'task-1',
    'project_id': 'project-1',
    'user_id': 'user-1',
  };

  test('TaskAssignee reads a required assignment with a profile', () {
    final parsed = TaskAssignee.fromJson({
      ...assignment,
      'is_required': true,
      'project_members': {
        'profiles': {
          'full_name': 'Ana',
          'email': 'ana@example.com',
          'avatar_url': 'avatar.png',
        },
      },
    });
    expect(parsed.isRequired, isTrue);
    expect(parsed.taskId, 'task-1');
    expect(parsed.projectId, 'project-1');
    expect(parsed.userId, 'user-1');
    expect(parsed.fullName, 'Ana');
    expect(parsed.email, 'ana@example.com');
    expect(parsed.avatarUrl, 'avatar.png');
  });

  test('TaskAssignee reads a voluntary assignment without a profile', () {
    final parsed = TaskAssignee.fromJson({...assignment, 'is_required': false});
    expect(parsed.isRequired, isFalse);
    expect(parsed.fullName, isNull);
    expect(parsed.email, isNull);
    expect(parsed.avatarUrl, isNull);
  });

  test('TaskAssignee defaults to required for legacy rows', () {
    expect(TaskAssignee.fromJson(assignment).isRequired, isTrue);
    expect(
      TaskAssignee.fromJson({...assignment, 'is_required': null}).isRequired,
      isTrue,
    );
  });
}
