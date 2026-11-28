enum TaskPriority { low, normal, high }

class Task {
  const Task({
    required this.id,
    required this.title,
    required this.notes,
    required this.priority,
    required this.createdAt,
    required this.updatedAt,
    required this.isCompleted,
    this.dueAt,
    this.tags = const [],
    this.category = 'General',
  });

  final String id;
  final String title;
  final String notes;
  final TaskPriority priority;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? dueAt;
  final bool isCompleted;
  final List<String> tags;
  final String category;

  Task copyWith({
    String? title,
    String? notes,
    TaskPriority? priority,
    DateTime? updatedAt,
    DateTime? dueAt,
    bool clearDueAt = false,
    bool? isCompleted,
    List<String>? tags,
    String? category,
  }) {
    return Task(
      id: id,
      title: title ?? this.title,
      notes: notes ?? this.notes,
      priority: priority ?? this.priority,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      dueAt: clearDueAt ? null : (dueAt ?? this.dueAt),
      isCompleted: isCompleted ?? this.isCompleted,
      tags: tags ?? this.tags,
      category: category ?? this.category,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'notes': notes,
        'priority': priority.name,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'dueAt': dueAt?.toUtc().toIso8601String(),
        'isCompleted': isCompleted,
        'tags': tags,
        'category': category,
      };

  factory Task.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final title = json['title'];
    final notes = json['notes'];
    final priority = json['priority'];
    final createdAt = json['createdAt'];
    final updatedAt = json['updatedAt'];
    final dueAt = json['dueAt'];
    final isCompleted = json['isCompleted'];
    final tags = json['tags'] ?? const <dynamic>[];
    final category = json['category'] ?? 'General';

    if (id is! String || id.isEmpty || id.length > 100) {
      throw const FormatException('Task ID is missing or invalid.');
    }
    if (title is! String || title.trim().isEmpty || title.length > 160) {
      throw const FormatException('Task title must contain 1 to 160 characters.');
    }
    if (notes is! String || notes.length > 5000) {
      throw const FormatException('Task notes are invalid or too long.');
    }
    if (priority is! String || !TaskPriority.values.any((value) => value.name == priority)) {
      throw const FormatException('Task priority is invalid.');
    }
    if (createdAt is! String || updatedAt is! String) {
      throw const FormatException('Task timestamps are missing.');
    }
    if (isCompleted is! bool || (dueAt != null && dueAt is! String) || tags is! List || tags.length > 10 || tags.any((tag) => tag is! String || tag.trim().isEmpty || tag.length > 24) || category is! String || category.trim().isEmpty || category.trim().length > 40) {
      throw const FormatException('Task completion or due date is invalid.');
    }

    final created = DateTime.tryParse(createdAt);
    final updated = DateTime.tryParse(updatedAt);
    final due = dueAt == null ? null : DateTime.tryParse(dueAt as String);
    if (created == null || updated == null || (dueAt != null && due == null)) {
      throw const FormatException('Task contains an invalid date.');
    }

    return Task(
      id: id,
      title: title.trim(),
      notes: notes,
      priority: TaskPriority.values.byName(priority),
      createdAt: created,
      updatedAt: updated,
      dueAt: due,
      isCompleted: isCompleted,
      tags: tags.cast<String>().map((tag) => tag.trim()).toList(growable: false),
      category: category.trim(),
    );
  }
}
