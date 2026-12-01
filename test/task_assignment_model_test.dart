import 'package:flutter_test/flutter_test.dart';
import 'package:tracktify/core/models/task.dart';
import 'package:tracktify/core/models/project.dart';
import 'package:tracktify/features/task_list/task_list_screen.dart';
import 'package:tracktify/features/project/task_assignee.dart';

void main() {
  const task = {
    'id': 'task-1',
    'project_id': 'project-1',
    'title': 'Review',
    'status': TaskStatus.inProgress,
  };

  const project = {
    'id': 'project-1',
    'name': 'Review',
    'invite_code': 'ABC',
    'status': 'in_progress',
  };

  test(
    'Both models read WITA wall time and write the complete UTC instant',
    () {
      for (final source in [
        '2026-12-09T23:30:12.456789Z',
        '2026-12-10T07:30:12.456789+08:00',
      ]) {
        final t = Task.fromJson({...task, 'due_date': source});
        final p = Project.fromJson({...project, 'due_date': source});
        for (final d in [t.dueDate!, p.dueDate!]) {
          expect([d.day, d.hour, d.minute], [10, 7, 30]);
        }
        for (final json in [t.toInsertJson(), p.toInsertJson()]) {
          expect(json['due_date'], '2026-12-09T23:30:12.456789Z');
        }
      }
    },
  );

  test('Legacy date-only values match the 23:59 WITA migration', () {
    expect(
      Task.fromJson({...task, 'due_date': '2026-12-05'})
          .toInsertJson()['due_date'],
      '2026-12-05T15:59:00.000Z',
    );
  });

  test('Both models preserve absent and null deadlines', () {
    for (final json in [
      Task.fromJson(task).toInsertJson(),
      Project.fromJson(project).toInsertJson(),
      Task.fromJson({...task, 'due_date': null}).toInsertJson(),
      Project.fromJson({...project, 'due_date': null}).toInsertJson(),
    ]) {
      expect(json, containsPair('due_date', null));
    }
  });

  test(
    'Home filters use midnight, Monday and the first of the month in WITA',
    () {
      final monday = DateTime.utc(2027, 1, 31, 16); // Feb 1 00:00 WITA
      final sunday = monday.subtract(const Duration(minutes: 1));
      for (final filter in [
        TimeFilter.today,
        TimeFilter.week,
        TimeFilter.month,
      ]) {
        expect(matchesDeadlineFilter(filter, sunday, monday), isFalse);
        expect(matchesDeadlineFilter(filter, monday, monday), isTrue);
      }
      final nextSunday = monday.add(const Duration(days: 6));
      expect(
        matchesDeadlineFilter(TimeFilter.today, nextSunday, monday),
        isFalse,
      );
      expect(
        matchesDeadlineFilter(TimeFilter.week, nextSunday, monday),
        isTrue,
      );
      expect(
        matchesDeadlineFilter(
          TimeFilter.week,
          monday.add(const Duration(days: 7)),
          monday,
        ),
        isFalse,
      );
      expect(
        matchesDeadlineFilter(TimeFilter.month, nextSunday, monday),
        isTrue,
      );
    },
  );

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
