class Reminder {
  final int? id;
  final int listId;
  final String title;
  final String? notes;
  final bool isCompleted;
  final String? dueDate;
  final bool isFlagged;
  final int priority;
  final String? recurrenceRule;
  final int? notifyBeforeMinutes; // Minutes before due date to notify
  final String createdAt;
  final String updatedAt;
  final String? completedAt; // When the reminder was marked as completed

  Reminder({
    this.id,
    required this.listId,
    required this.title,
    this.notes,
    this.isCompleted = false,
    this.dueDate,
    this.isFlagged = false,
    this.priority = 0,
    this.recurrenceRule,
    this.notifyBeforeMinutes,
    required this.createdAt,
    required this.updatedAt,
    this.completedAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'list_id': listId,
      'title': title,
      'notes': notes,
      'is_completed': isCompleted ? 1 : 0,
      'due_date': dueDate,
      'is_flagged': isFlagged ? 1 : 0,
      'priority': priority,
      'recurrence_rule': recurrenceRule,
      'notify_before_minutes': notifyBeforeMinutes,
      'created_at': createdAt,
      'updated_at': updatedAt,
      'completed_at': completedAt,
    };
  }

  factory Reminder.fromMap(Map<String, dynamic> map) {
    return Reminder(
      id: map['id'],
      listId: map['list_id'],
      title: map['title'],
      notes: map['notes'],
      isCompleted: map['is_completed'] == 1,
      dueDate: map['due_date'],
      isFlagged: map['is_flagged'] == 1,
      priority: map['priority'] ?? 0,
      recurrenceRule: map['recurrence_rule'],
      notifyBeforeMinutes: map['notify_before_minutes'],
      createdAt: map['created_at'],
      updatedAt: map['updated_at'],
      completedAt: map['completed_at'],
    );
  }

  Reminder copyWith({
    int? id,
    int? listId,
    String? title,
    String? notes,
    bool? isCompleted,
    String? dueDate,
    bool? isFlagged,
    int? priority,
    String? recurrenceRule,
    int? notifyBeforeMinutes,
    String? createdAt,
    String? updatedAt,
    String? completedAt,
  }) {
    return Reminder(
      id: id ?? this.id,
      listId: listId ?? this.listId,
      title: title ?? this.title,
      notes: notes ?? this.notes,
      isCompleted: isCompleted ?? this.isCompleted,
      dueDate: dueDate ?? this.dueDate,
      isFlagged: isFlagged ?? this.isFlagged,
      priority: priority ?? this.priority,
      recurrenceRule: recurrenceRule ?? this.recurrenceRule,
      notifyBeforeMinutes: notifyBeforeMinutes ?? this.notifyBeforeMinutes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      completedAt: completedAt ?? this.completedAt,
    );
  }
}
