class PersonProfile {
  final int? id;
  final String name;
  final String? selfExpectations; // 5. 对自己的期待
  final String createdAt;
  final String updatedAt;
  final int sortOrder;
  final bool isPinned;
  final int? tagColor; // ARGB int value for the tag color

  PersonProfile({
    this.id,
    required this.name,
    this.selfExpectations,
    required this.createdAt,
    required this.updatedAt,
    this.sortOrder = 0,
    this.isPinned = false,
    this.tagColor,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'self_expectations': selfExpectations,
      'created_at': createdAt,
      'updated_at': updatedAt,
      'sort_order': sortOrder,
      'is_pinned': isPinned ? 1 : 0,
      'tag_color': tagColor,
    };
  }

  factory PersonProfile.fromMap(Map<String, dynamic> map) {
    return PersonProfile(
      id: map['id'],
      name: map['name'],
      selfExpectations: map['self_expectations'],
      createdAt: map['created_at'],
      updatedAt: map['updated_at'],
      sortOrder: map['sort_order'] ?? 0,
      isPinned: (map['is_pinned'] ?? 0) == 1,
      tagColor: map['tag_color'],
    );
  }
}

class PersonTrait {
  final int? id;
  final int personId;
  final String category; // 'MBTI' or 'EXPERIENCE'
  final String dimension; // e.g., 'ISTJ', 'SelfEsteem', 'Approval'
  final String type; // 'EVALUATION', 'NOTE', 'BELIEF'
  final String content;
  final String createdAt;

  PersonTrait({
    this.id,
    required this.personId,
    required this.category,
    required this.dimension,
    required this.type,
    required this.content,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'person_id': personId,
      'category': category,
      'dimension': dimension,
      'type': type,
      'content': content,
      'created_at': createdAt,
    };
  }

  static PersonTrait fromMap(Map<String, dynamic> map) {
    return PersonTrait(
      id: map['id'],
      personId: map['person_id'],
      category: map['category'],
      dimension: map['dimension'],
      type: map['type'],
      content: map['content'],
      createdAt: map['created_at'],
    );
  }
}

class PersonPerception {
  final int? id;
  final int personId;
  final String type; // 'THEIR_VIEW' (3), 'MY_VIEW' (4)
  final String polarity; // 'POSITIVE', 'NEGATIVE'
  final String content;
  final String? copingRemark;
  final String createdAt;

  PersonPerception({
    this.id,
    required this.personId,
    required this.type,
    required this.polarity,
    required this.content,
    this.copingRemark,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'person_id': personId,
      'type': type,
      'polarity': polarity,
      'content': content,
      'coping_remark': copingRemark,
      'created_at': createdAt,
    };
  }

  static PersonPerception fromMap(Map<String, dynamic> map) {
    return PersonPerception(
      id: map['id'],
      personId: map['person_id'],
      type: map['type'],
      polarity: map['polarity'],
      content: map['content'],
      copingRemark: map['coping_remark'],
      createdAt: map['created_at'],
    );
  }
}

class PersonEvent {
  final int? id;
  final int personId;
  final String content;
  final String eventDate;
  final String createdAt;

  PersonEvent({
    this.id,
    required this.personId,
    required this.content,
    required this.eventDate,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'person_id': personId,
      'content': content,
      'event_date': eventDate,
      'created_at': createdAt,
    };
  }

  static PersonEvent fromMap(Map<String, dynamic> map) {
    return PersonEvent(
      id: map['id'],
      personId: map['person_id'],
      content: map['content'],
      eventDate: map['event_date'],
      createdAt: map['created_at'],
    );
  }
}
