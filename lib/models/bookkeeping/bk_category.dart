class BkCategory {
  final int? id;
  final int bookId;
  final String type;
  final String name;
  final String? iconKey;
  final int sortOrder;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  const BkCategory({
    this.id,
    required this.bookId,
    required this.type,
    required this.name,
    required this.iconKey,
    required this.sortOrder,
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'book_id': bookId,
      'type': type,
      'name': name,
      'icon_key': iconKey,
      'sort_order': sortOrder,
      'is_active': isActive ? 1 : 0,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  static BkCategory fromMap(Map<String, dynamic> map) {
    return BkCategory(
      id: map['id'] as int?,
      bookId: map['book_id'] as int,
      type: map['type'] as String,
      name: map['name'] as String,
      iconKey: map['icon_key'] as String?,
      sortOrder: (map['sort_order'] as int?) ?? 0,
      isActive: ((map['is_active'] as int?) ?? 1) == 1,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}

