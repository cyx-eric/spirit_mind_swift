class DiaryNote {
  final int? id;
  final int folderId;
  final String title;
  final String content;
  final String createdAt;
  final String updatedAt;
  final bool isPinned;

  DiaryNote({
    this.id,
    required this.folderId,
    required this.title,
    required this.content,
    required this.createdAt,
    required this.updatedAt,
    this.isPinned = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'folder_id': folderId,
      'title': title,
      'content': content,
      'created_at': createdAt,
      'updated_at': updatedAt,
      'is_pinned': isPinned ? 1 : 0,
    };
  }

  factory DiaryNote.fromMap(Map<String, dynamic> map) {
    return DiaryNote(
      id: map['id'],
      folderId: map['folder_id'],
      title: map['title'],
      content: map['content'],
      createdAt: map['created_at'],
      updatedAt: map['updated_at'],
      isPinned: (map['is_pinned'] ?? 0) == 1,
    );
  }
}
