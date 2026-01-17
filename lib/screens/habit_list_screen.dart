import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:intl/intl.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import '../models/habit_record.dart';
import '../db/database_helper.dart';
import 'habit_input_screen.dart';
import 'habit_detail_screen.dart';

class HabitListScreen extends StatefulWidget {
  const HabitListScreen({Key? key}) : super(key: key);

  @override
  State<HabitListScreen> createState() => _HabitListScreenState();
}

class _HabitListScreenState extends State<HabitListScreen> {
  late Future<List<HabitRecord>> _recordsFuture;

  @override
  void initState() {
    super.initState();
    _refreshRecords();
  }

  void _refreshRecords() {
    setState(() {
      _recordsFuture = DatabaseHelper.instance.readAllHabits();
    });
  }

  Future<void> _deleteRecord(HabitRecord record) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('删除记录'),
        content: const Text('确定要删除这条记录吗？'),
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
      _refreshRecords();
    }
  }

  Future<void> _togglePin(HabitRecord record) async {
    final updatedRecord = HabitRecord(
      id: record.id,
      timestamp: record.timestamp,
      description: record.description,
      benefits: record.benefits,
      cue: record.cue,
      abilities: record.abilities,
      specificPlans: record.specificPlans,
      status: record.status,
      isPinned: !record.isPinned,
    );
    await DatabaseHelper.instance.updateHabit(updatedRecord);
    _refreshRecords();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // AppBar removed to avoid duplication with HomeScreen
      body: FutureBuilder<List<HabitRecord>>(
        future: _recordsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          } else if (snapshot.hasError) {
            return Center(child: Text('Error: ${snapshot.error}'));
          } else if (!snapshot.hasData || snapshot.data!.isEmpty) {
            return const Center(
              child: Text(
                '还没有习惯记录，点击右下角添加',
                style: TextStyle(fontSize: 16, color: Colors.grey),
              ),
            );
          }

          final records = snapshot.data!;

          return ListView.builder(
            itemCount: records.length,
            padding: const EdgeInsets.all(8),
            itemBuilder: (context, index) {
              final record = records[index];
              return Card(
                elevation: 2,
                margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                color: record.isPinned ? const Color(0xFF2C2C2E) : null,
                clipBehavior: Clip.antiAlias,
                child: Slidable(
                  key: Key(record.id.toString()),
                  endActionPane: ActionPane(
                    motion: const ScrollMotion(),
                    children: [
                      SlidableAction(
                        onPressed: (context) => _togglePin(record),
                        backgroundColor: const Color(0xFF616161),
                        foregroundColor: Colors.white,
                        icon: record.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
                        label: record.isPinned ? '取消置顶' : '置顶',
                      ),
                      SlidableAction(
                        onPressed: (context) => _deleteRecord(record),
                        backgroundColor: const Color(0xFFFE4A49),
                        foregroundColor: Colors.white,
                        icon: Icons.delete,
                        label: '删除',
                      ),
                    ],
                  ),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: record.status.color,
                      child: Icon(record.status.icon, color: Colors.white),
                    ),
                    title: Text(
                      record.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          margin: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(
                            color: record.status.color.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: record.status.color, width: 0.5),
                          ),
                          child: Text(
                            record.status.label,
                            style: TextStyle(fontSize: 10, color: record.status.color),
                          ),
                        ),
                        Text(
                          DateFormat('yyyy-MM-dd HH:mm').format(record.timestamp),
                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                    trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                    onTap: () async {
                      final result = await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => HabitDetailScreen(record: record),
                        ),
                      );
                      if (result == true) {
                        _refreshRecords();
                      }
                    },
                    // onLongPress: () => _deleteRecord(record), // Removed in favor of Slidable
                  ),
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: '添加习惯',
        heroTag: 'habit_fab',
        onPressed: () async {
          final result = await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => const HabitInputScreen(),
            ),
          );
          if (result == true && mounted) {
            _refreshRecords();
          }
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}
