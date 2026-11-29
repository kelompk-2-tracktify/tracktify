class TaskAssignee {
  final String taskId;
  final String projectId;
  final String userId;
  final String? fullName;
  final String? email;
  final String? avatarUrl;
  final bool isRequired;

  const TaskAssignee({
    required this.taskId,
    required this.projectId,
    required this.userId,
    this.fullName,
    this.email,
    this.avatarUrl,
    required this.isRequired,
  });

  factory TaskAssignee.fromJson(Map<String, dynamic> json) {
    final profile = json['project_members']?['profiles'];
    return TaskAssignee(
      taskId: json['task_id'],
      projectId: json['project_id'],
      userId: json['user_id'],
      fullName: profile?['full_name'],
      email: profile?['email'],
      avatarUrl: profile?['avatar_url'],
      isRequired: json['is_required'] != false,
    );
  }
}
