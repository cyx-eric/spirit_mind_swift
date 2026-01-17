class BkTransaction {
  final int? id;
  final int bookId;
  final String type;
  final double amount;
  final int categoryId;
  final int accountId;
  final DateTime occurredAt;
  final String? note;
  final bool isLargeExpense;
  final bool isFrequent;
  final DateTime? deletedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? categoryName;
  final String? accountName;

  const BkTransaction({
    this.id,
    required this.bookId,
    required this.type,
    required this.amount,
    required this.categoryId,
    required this.accountId,
    required this.occurredAt,
    required this.note,
    this.isLargeExpense = false,
    this.isFrequent = true,
    required this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
    this.categoryName,
    this.accountName,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'book_id': bookId,
      'type': type,
      'amount': amount,
      'category_id': categoryId,
      'account_id': accountId,
      'occurred_at': occurredAt.toIso8601String(),
      'note': note,
      'is_large_expense': isLargeExpense ? 1 : 0,
      'is_frequent': isFrequent ? 1 : 0,
      'deleted_at': deletedAt?.toIso8601String(),
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  static BkTransaction fromMap(Map<String, dynamic> map) {
    return BkTransaction(
      id: map['id'] as int?,
      bookId: map['book_id'] as int,
      type: map['type'] as String,
      amount: (map['amount'] as num).toDouble(),
      categoryId: map['category_id'] as int,
      accountId: map['account_id'] as int,
      occurredAt: DateTime.parse(map['occurred_at'] as String),
      note: map['note'] as String?,
      isLargeExpense: (map['is_large_expense'] as int?) == 1,
      isFrequent: (map['is_frequent'] as int?) != 0,
      deletedAt: map['deleted_at'] == null ? null : DateTime.parse(map['deleted_at'] as String),
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      categoryName: map['category_name'] as String?,
      accountName: map['account_name'] as String?,
    );
  }
}

