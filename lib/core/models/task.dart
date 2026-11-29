class TaskStatus {
  static const todo = 'todo';
  static const inProgress = 'in_progress';
  static const completed = 'completed';
  static const cancelled = 'cancelled';
}

class Task {
  final String id;
  final String projectId;
  final String title;
  final String? description;
  final DateTime? dueDate;
  final String status;

  const Task({
    required this.id,
    required this.projectId,
    required this.title,
    this.description,
    this.dueDate,
    this.status = TaskStatus.todo,
  });

  factory Task.fromJson(Map<String, dynamic> j) => Task(
    id: j['id'],
    projectId: j['project_id'],
    title: j['title'],
    description: j['description'],
    dueDate: j['due_date'] == null
        ? null
        : DateTime.parse(j['due_date'] as String),
    status: j['status'],
  );

  Map<String, dynamic> toInsertJson() => {
    'project_id': projectId,
    'title': title,
    'description': description,
    'due_date': dueDate?.toIso8601String().substring(0, 10),
    'status': status,
  };
}
