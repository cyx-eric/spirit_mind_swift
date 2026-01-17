import 'dart:convert';
import 'package:flutter/material.dart';

enum HabitStatus {
  planned,    // 计划养成
  inProgress, // 养成中
  established // 已养成
}

extension HabitStatusExtension on HabitStatus {
  String get label {
    switch (this) {
      case HabitStatus.planned: return '计划养成';
      case HabitStatus.inProgress: return '养成中';
      case HabitStatus.established: return '已养成';
    }
  }

  IconData get icon {
    switch (this) {
      case HabitStatus.planned: return Icons.schedule;
      case HabitStatus.inProgress: return Icons.directions_run;
      case HabitStatus.established: return Icons.emoji_events;
    }
  }

  Color get color {
    switch (this) {
      case HabitStatus.planned: return Colors.blueGrey;
      case HabitStatus.inProgress: return Colors.orange;
      case HabitStatus.established: return Colors.green;
    }
  }
}

class AbilityItem {
  final String description; // 能力描述
  final int score; // 0-100
  final String status;
  final String obstacle;

  AbilityItem({
    required this.description,
    required this.score,
    required this.status,
    required this.obstacle,
  });

  Map<String, dynamic> toMap() {
    return {
      'description': description,
      'score': score,
      'status': status,
      'obstacle': obstacle,
    };
  }

  factory AbilityItem.fromMap(Map<String, dynamic> map) {
    return AbilityItem(
      description: map['description'] ?? '',
      score: map['score'] ?? 0,
      status: map['status'] ?? '',
      obstacle: map['obstacle'] ?? '',
    );
  }
}

class HabitPlanItem {
  final String time; // 时间
  final String action; // 动作

  HabitPlanItem({
    required this.time,
    required this.action,
  });

  Map<String, dynamic> toMap() {
    return {
      'time': time,
      'action': action,
    };
  }

  factory HabitPlanItem.fromMap(Map<String, dynamic> map) {
    return HabitPlanItem(
      time: map['time'] ?? '',
      action: map['action'] ?? '',
    );
  }
}

class HabitRecord {
  final int? id;
  final DateTime timestamp;
  final String description; // A. 要养成的习惯描述
  final String benefits; // B. 能够给自己带来的好处
  final String cue; // C. 提示
  final String abilities; // D. 能力 (JSON List of AbilityItem)
  final String specificPlans; // E. 具体计划 (JSON List of HabitPlanItem)
  final HabitStatus status; // 习惯状态
  final bool isPinned;

  HabitRecord({
    this.id,
    required this.timestamp,
    required this.description,
    required this.benefits,
    required this.cue,
    required this.abilities,
    this.specificPlans = '[]',
    this.status = HabitStatus.inProgress,
    this.isPinned = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'timestamp': timestamp.toIso8601String(),
      'description': description,
      'benefits': benefits,
      'cue': cue,
      'abilities': abilities,
      'specific_plans': specificPlans,
      'status': status.name,
      'is_pinned': isPinned ? 1 : 0,
    };
  }

  factory HabitRecord.fromMap(Map<String, dynamic> map) {
    return HabitRecord(
      id: map['id'],
      timestamp: DateTime.parse(map['timestamp']),
      description: map['description'],
      benefits: map['benefits'],
      cue: map['cue'],
      abilities: map['abilities'],
      specificPlans: map['specific_plans'] ?? '[]',
      status: map['status'] != null 
          ? HabitStatus.values.firstWhere(
              (e) => e.name == map['status'], 
              orElse: () => HabitStatus.inProgress
            )
          : HabitStatus.inProgress,
      isPinned: (map['is_pinned'] ?? 0) == 1,
    );
  }

  List<AbilityItem> get abilityList {
    if (abilities.isEmpty) return [];
    try {
      final List<dynamic> list = jsonDecode(abilities);
      return list.map((e) => AbilityItem.fromMap(e)).toList();
    } catch (e) {
      return [];
    }
  }

  List<HabitPlanItem> get planList {
    if (specificPlans.isEmpty) return [];
    try {
      final List<dynamic> list = jsonDecode(specificPlans);
      return list.map((e) => HabitPlanItem.fromMap(e)).toList();
    } catch (e) {
      return [];
    }
  }
}
