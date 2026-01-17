class BehaviorAnalysisRecord {
  final int? id;
  final DateTime timestamp;
  final String description; // 事情描述
  final String motivations; // 动机 (JSON List<String>)
  final String motivationAnalyses; // 动机分析 (JSON List<String>)
  final String constraints; // 约束 (JSON List<String>)
  final String refutations; // 约束的反驳 (JSON List<String>)
  final bool isPinned;

  BehaviorAnalysisRecord({
    this.id,
    required this.timestamp,
    required this.description,
    required this.motivations,
    required this.motivationAnalyses,
    required this.constraints,
    required this.refutations,
    this.isPinned = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'timestamp': timestamp.toIso8601String(),
      'description': description,
      'motivations': motivations,
      'motivation_analyses': motivationAnalyses,
      'constraints': constraints,
      'refutations': refutations,
      'is_pinned': isPinned ? 1 : 0,
    };
  }

  factory BehaviorAnalysisRecord.fromMap(Map<String, dynamic> map) {
    return BehaviorAnalysisRecord(
      id: map['id'],
      timestamp: DateTime.parse(map['timestamp']),
      description: map['description'],
      motivations: map['motivations'],
      motivationAnalyses: map['motivation_analyses'] ?? '[]',
      constraints: map['constraints'],
      refutations: map['refutations'],
      isPinned: (map['is_pinned'] ?? 0) == 1,
    );
  }
}
