class SubtaskDraft {
  final String title;
  final String? description;
  final DateTime? dueDate;
  final List<String> assigneeIds;

  const SubtaskDraft({
    required this.title,
    this.description,
    this.dueDate,
    this.assigneeIds = const [],
  });

  Map<String, dynamic> toJson(String? formattedDueDate) => {
    'title': title,
    'description': description,
    'due_date': formattedDueDate,
    'assignee_ids': assigneeIds,
  };
}