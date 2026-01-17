class BkBalanceSheetSnapshot {
  final int? id;
  final int bookId;
  final DateTime asOfDate;
  final String currency;
  final DateTime createdAt;

  const BkBalanceSheetSnapshot({
    this.id,
    required this.bookId,
    required this.asOfDate,
    required this.currency,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'book_id': bookId,
      'as_of_date': asOfDate.toIso8601String(),
      'currency': currency,
      'created_at': createdAt.toIso8601String(),
    };
  }

  static BkBalanceSheetSnapshot fromMap(Map<String, dynamic> map) {
    return BkBalanceSheetSnapshot(
      id: map['id'] as int?,
      bookId: map['book_id'] as int,
      asOfDate: DateTime.parse(map['as_of_date'] as String),
      currency: (map['currency'] as String?) ?? 'CNY',
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

class BkBalanceSheetLine {
  final int? id;
  final int bookId;
  final int balanceSheetId;
  final String side;
  final String groupName;
  final String itemKey;
  final String itemName;
  final double amount;
  final int sortOrder;
  final DateTime createdAt;

  const BkBalanceSheetLine({
    this.id,
    required this.bookId,
    required this.balanceSheetId,
    required this.side,
    required this.groupName,
    required this.itemKey,
    required this.itemName,
    required this.amount,
    required this.sortOrder,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'book_id': bookId,
      'balance_sheet_id': balanceSheetId,
      'side': side,
      'group_name': groupName,
      'item_key': itemKey,
      'item_name': itemName,
      'amount': amount,
      'sort_order': sortOrder,
      'created_at': createdAt.toIso8601String(),
    };
  }

  static BkBalanceSheetLine fromMap(Map<String, dynamic> map) {
    return BkBalanceSheetLine(
      id: map['id'] as int?,
      bookId: map['book_id'] as int,
      balanceSheetId: map['balance_sheet_id'] as int,
      side: map['side'] as String,
      groupName: map['group_name'] as String,
      itemKey: map['item_key'] as String,
      itemName: map['item_name'] as String,
      amount: (map['amount'] as num?)?.toDouble() ?? 0,
      sortOrder: (map['sort_order'] as int?) ?? 0,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

