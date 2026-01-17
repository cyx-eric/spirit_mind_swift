class DiaryFolder {
  final int? id;
  final String name;
  final String createdAt;
  final String updatedAt;
  final bool isPinned;

  DiaryFolder({
    this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.isPinned = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'created_at': createdAt,
      'updated_at': updatedAt,
      'is_pinned': isPinned ? 1 : 0,
    };
  }

  factory DiaryFolder.fromMap(Map<String, dynamic> map) {
    return DiaryFolder(
      id: map['id'],
      name: map['name'],
      createdAt: map['created_at'],
      updatedAt: map['updated_at'],
      isPinned: (map['is_pinned'] ?? 0) == 1,
    );
  }
}
