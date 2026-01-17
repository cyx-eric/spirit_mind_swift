class BkAccount {
  final int? id;
  final int bookId;
  final String name;
  final String currency;
  final String? iconKey;
  final int sortOrder;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  const BkAccount({
    this.id,
    required this.bookId,
    required this.name,
    required this.currency,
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
      'name': name,
      'currency': currency,
      'icon_key': iconKey,
      'sort_order': sortOrder,
      'is_active': isActive ? 1 : 0,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  static BkAccount fromMap(Map<String, dynamic> map) {
    return BkAccount(
      id: map['id'] as int?,
      bookId: map['book_id'] as int,
      name: map['name'] as String,
      currency: (map['currency'] as String?) ?? 'CNY',
      iconKey: map['icon_key'] as String?,
      sortOrder: (map['sort_order'] as int?) ?? 0,
      isActive: ((map['is_active'] as int?) ?? 1) == 1,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}

