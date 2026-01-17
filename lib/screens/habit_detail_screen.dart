import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/habit_record.dart';
import '../db/database_helper.dart';
import 'habit_input_screen.dart';

class HabitDetailScreen extends StatelessWidget {
  final HabitRecord record;

  const HabitDetailScreen({Key? key, required this.record}) : super(key: key);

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
      await DatabaseHelper.instance.deleteHabit(record.id!);
      if (context.mounted) {
        Navigator.pop(context, true);
      }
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
    final abilities = record.abilityList;
    final plans = record.planList;

    return Scaffold(
      appBar: AppBar(
        title: const Text('习惯详情'),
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
                  builder: (context) => HabitInputScreen(record: record),
                ),
              );
              if (result == true && context.mounted) {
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
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  DateFormat('yyyy-MM-dd HH:mm').format(record.timestamp),
                  style: const TextStyle(fontSize: 14, color: Colors.grey),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: record.status.color.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: record.status.color),
                  ),
                  child: Row(
                    children: [
                      Icon(record.status.icon, size: 16, color: record.status.color),
                      const SizedBox(width: 6),
                      Text(
                        record.status.label,
                        style: TextStyle(color: record.status.color, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            _buildSection(
              context,
              'A. 习惯描述',
              Text(
                record.description,
                style: const TextStyle(fontSize: 16, height: 1.5),
              ),
            ),

            _buildSection(
              context,
              'B. 好处',
              Text(
                record.benefits.isEmpty ? '未填写' : record.benefits,
                style: const TextStyle(fontSize: 16, height: 1.5),
              ),
            ),

            _buildSection(
              context,
              'C. 提示 (Cue)',
              Row(
                children: [
                  const Icon(Icons.notifications_active, color: Colors.amber),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      record.cue.isEmpty ? '未设置' : record.cue,
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                ],
              ),
            ),

            _buildSection(
              context,
              'D. 具体计划 (Specific Plans)',
              plans.isEmpty
                  ? const Text('未制定计划', style: TextStyle(color: Colors.grey))
                  : Column(
                      children: plans.map((plan) {
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Theme.of(context).dividerColor),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.schedule, size: 20, color: Theme.of(context).colorScheme.primary),
                              const SizedBox(width: 8),
                              Expanded(
                                child: RichText(
                                  text: TextSpan(
                                    style: TextStyle(color: Theme.of(context).textTheme.bodyLarge?.color, fontSize: 15),
                                    children: [
                                      const TextSpan(text: '如果在 '),
                                      TextSpan(text: plan.time, style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary)),
                                      const TextSpan(text: '，那么我就 '),
                                      TextSpan(text: plan.action, style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary)),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
            ),

            _buildSection(
              context,
              'E. 能力分析',
              Column(
                children: abilities.map((item) {
                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Theme.of(context).dividerColor),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const Text('能力: ', style: TextStyle(fontWeight: FontWeight.bold)),
                            Expanded(child: Text(item.description.isEmpty ? '未填写' : item.description, style: const TextStyle(fontWeight: FontWeight.w500))),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const Text('打分: ', style: TextStyle(fontWeight: FontWeight.bold)),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: _getScoreColor(item.score),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '${item.score}',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('现状: ', style: TextStyle(fontWeight: FontWeight.bold)),
                            Expanded(child: Text(item.status)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('阻碍: ', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.redAccent)),
                            Expanded(child: Text(item.obstacle)),
                          ],
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _getScoreColor(int score) {
    if (score >= 80) return Colors.green;
    if (score >= 60) return Colors.orange;
    return Colors.red;
  }
}
