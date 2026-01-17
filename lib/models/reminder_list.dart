class ReminderList {
  final int? id;
  final String name;
  final int color;
  final int icon;
  final String createdAt;
  final int sortOrder;

  ReminderList({
    this.id,
    required this.name,
    required this.color,
    required this.icon,
    required this.createdAt,
    this.sortOrder = 0,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'color': color,
      'icon': icon,
      'created_at': createdAt,
      'sort_order': sortOrder,
    };
  }

  factory ReminderList.fromMap(Map<String, dynamic> map) {
    return ReminderList(
      id: map['id'],
      name: map['name'],
      color: map['color'],
      icon: map['icon'],
      createdAt: map['created_at'],
      sortOrder: map['sort_order'] ?? 0,
    );
  }
}
