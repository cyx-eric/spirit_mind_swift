class AbcdeRecord {
  final int? id;
  final DateTime timestamp;
  final String adversity;
  final String beliefs;
  final String consequences;
  final String disputation;
  final String newEffect;
  final bool isPinned;

  AbcdeRecord({
    this.id,
    required this.timestamp,
    required this.adversity,
    required this.beliefs,
    required this.consequences,
    required this.disputation,
    required this.newEffect,
    this.isPinned = false,
  });

  // Convert a Record into a Map. The keys must correspond to the names of the
  // columns in the database.
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'timestamp': timestamp.toIso8601String(),
      'adversity': adversity,
      'beliefs': beliefs,
      'consequences': consequences,
      'disputation': disputation,
      'newEffect': newEffect,
      'is_pinned': isPinned ? 1 : 0,
    };
  }

  // Implement toString to make it easier to see information about
  // each record when using the print statement.
  @override
  String toString() {
    return 'AbcdeRecord{id: $id, timestamp: $timestamp, adversity: $adversity, beliefs: $beliefs, consequences: $consequences, disputation: $disputation, newEffect: $newEffect, isPinned: $isPinned}';
  }

  factory AbcdeRecord.fromMap(Map<String, dynamic> map) {
    return AbcdeRecord(
      id: map['id'],
      timestamp: DateTime.parse(map['timestamp']),
      adversity: map['adversity'],
      beliefs: map['beliefs'],
      consequences: map['consequences'],
      disputation: map['disputation'],
      newEffect: map['newEffect'],
      isPinned: (map['is_pinned'] ?? 0) == 1,
    );
  }
}
