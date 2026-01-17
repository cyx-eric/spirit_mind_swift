import 'dart:convert';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/abcde_record.dart';
import 'input_screen.dart';
import '../db/database_helper.dart';

class DetailScreen extends StatelessWidget {
  final AbcdeRecord record;

  const DetailScreen({Key? key, required this.record}) : super(key: key);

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
      await DatabaseHelper.instance.delete(record.id!);
      if (context.mounted) {
        Navigator.pop(context, true);
      }
    }
  }

  Widget _buildSection(BuildContext context, String title, String content, Color color) {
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
                color: color, 
              ),
            ),
            const Divider(),
            Text(
              content,
              style: const TextStyle(fontSize: 16, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  List<String> _tryParseList(String jsonString) {
    if (jsonString.isEmpty) return [];
    try {
      final List<dynamic> list = jsonDecode(jsonString);
      return list.map((e) => e.toString()).toList();
    } catch (e) {
      // Not a JSON list, treat as single plain text
      return [jsonString];
    }
  }

  Widget _buildBeliefDisputationList(BuildContext context, String beliefsJson, String disputationJson) {
    List<String> beliefs = _tryParseList(beliefsJson);
    List<String> disputations = _tryParseList(disputationJson);
    
    // Ensure lists are same length for display purposes
    int maxLen = beliefs.length > disputations.length ? beliefs.length : disputations.length;
    
    return Column(
      children: List.generate(maxLen, (index) {
        String b = index < beliefs.length ? beliefs[index] : '';
        String d = index < disputations.length ? disputations[index] : '';
        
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
                Row(
                  children: [
                    const Icon(Icons.psychology, color: Colors.orange, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'B - Belief (信念)',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.orangeAccent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(b, style: const TextStyle(fontSize: 16, height: 1.5)),
                const Divider(height: 24),
                Row(
                  children: [
                    const Icon(Icons.gavel, color: Colors.blue, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'D - Disputation (驳斥)',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.blueAccent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(d, style: const TextStyle(fontSize: 16, height: 1.5)),
              ],
            ),
          ),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('记录详情'),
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
                  builder: (context) => InputScreen(record: record),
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
            _buildSection(context, 'A - Adversity (逆境)', record.adversity, Colors.redAccent),
            _buildSection(context, 'C - Consequences (结果)', record.consequences, Colors.amber),
            
            const SizedBox(height: 8),
            Text(
              'B & D - Beliefs & Disputation',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary),
            ),
            const SizedBox(height: 8),
            _buildBeliefDisputationList(context, record.beliefs, record.disputation),
            
            _buildSection(context, 'E - New Effect (新后果)', record.newEffect, Colors.greenAccent),
          ],
        ),
      ),
    );
  }
}
