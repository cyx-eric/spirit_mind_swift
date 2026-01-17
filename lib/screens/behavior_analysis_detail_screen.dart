import 'dart:convert';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/behavior_analysis_record.dart';
import '../db/database_helper.dart';
import 'behavior_analysis_input_screen.dart';

class BehaviorAnalysisDetailScreen extends StatelessWidget {
  final BehaviorAnalysisRecord record;

  const BehaviorAnalysisDetailScreen({Key? key, required this.record}) : super(key: key);

  Future<void> _deleteRecord(BuildContext context) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('删除记录'),
        content: const Text('确定要删除这条记录吗？删除后无法恢复。'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, true),
            isDestructiveAction: true,
            child: const Text('删除'),
          ),
        ],
      ),
    );

    if (confirmed == true && record.id != null) {
      await DatabaseHelper.instance.deleteBehaviorAnalysis(record.id!);
      if (context.mounted) {
        Navigator.pop(context, true);
      }
    }
  }

  List<String> _tryParseList(String jsonString) {
    if (jsonString.isEmpty) return [];
    try {
      final List<dynamic> list = jsonDecode(jsonString);
      return list.map((e) => e.toString()).toList();
    } catch (e) {
      return [jsonString];
    }
  }

  Widget _buildSection(BuildContext context, String title, Widget content) {
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      elevation: 0,
      color: Theme.of(context).cardTheme.color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).dividerColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const Divider(),
            content,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final motivations = _tryParseList(record.motivations);
    final constraints = _tryParseList(record.constraints);
    final refutations = _tryParseList(record.refutations);

    return Scaffold(
      appBar: AppBar(
        title: const Text('行为分析详情'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline, color: Colors.red),
            onPressed: () => _deleteRecord(context),
            tooltip: '删除记录',
          ),
          IconButton(
            icon: const Icon(Icons.edit),
            onPressed: () async {
              final result = await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => BehaviorAnalysisInputScreen(record: record),
                ),
              );
              if (result == true) {
                Navigator.pop(context, true);
              }
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              DateFormat('yyyy-MM-dd HH:mm').format(record.timestamp),
              style: const TextStyle(fontSize: 14, color: Colors.grey),
            ),
            const SizedBox(height: 16),
            
            _buildSection(
              context,
              '1. 事情描述',
              Text(
                record.description,
                style: const TextStyle(fontSize: 16, height: 1.5),
              ),
            ),

            _buildSection(
              context,
              '2. 动机可能性',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: motivations.map((m) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4.0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('• ', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      Expanded(child: Text(m, style: const TextStyle(fontSize: 16))),
                    ],
                  ),
                )).toList(),
              ),
            ),

            _buildSection(
              context,
              '3. 约束及反驳',
              Column(
                children: List.generate(
                  constraints.length > refutations.length ? constraints.length : refutations.length,
                  (index) {
                    final c = index < constraints.length ? constraints[index] : '';
                    final r = index < refutations.length ? refutations[index] : '';
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Theme.of(context).dividerColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.lock_outline, size: 16, color: Colors.orange),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text('约束: $c', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              const Icon(Icons.key, size: 16, color: Colors.greenAccent),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text('反驳: $r', style: const TextStyle(fontSize: 15)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
