import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:intl/intl.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import '../models/abcde_record.dart';
import '../db/database_helper.dart';
import 'input_screen.dart';
import 'detail_screen.dart';

class CognitiveDiaryListScreen extends StatefulWidget {
  const CognitiveDiaryListScreen({Key? key}) : super(key: key);

  @override
  _CognitiveDiaryListScreenState createState() => _CognitiveDiaryListScreenState();
}

class _CognitiveDiaryListScreenState extends State<CognitiveDiaryListScreen> {
  late Future<List<AbcdeRecord>> _recordsFuture;

  @override
  void initState() {
    super.initState();
    _refreshRecords();
  }

  Future<void> _refreshRecords() async {
    setState(() {
      _recordsFuture = DatabaseHelper.instance.readAllRecords();
    });
    await _recordsFuture;
  }

  Future<void> _deleteRecord(AbcdeRecord record) async {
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
      await DatabaseHelper.instance.delete(record.id!);
      _refreshRecords();
    }
  }

  Future<void> _togglePin(AbcdeRecord record) async {
    final updatedRecord = AbcdeRecord(
      id: record.id,
      timestamp: record.timestamp,
      adversity: record.adversity,
      beliefs: record.beliefs,
      consequences: record.consequences,
      disputation: record.disputation,
      newEffect: record.newEffect,
      isPinned: !record.isPinned,
    );
    await DatabaseHelper.instance.update(updatedRecord);
    _refreshRecords();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // AppBar removed to avoid duplication with HomeScreen
      body: RefreshIndicator(
        onRefresh: _refreshRecords,
        child: FutureBuilder<List<AbcdeRecord>>(
          future: _recordsFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            } else if (snapshot.hasError) {
              return Center(child: Text('Error: ${snapshot.error}'));
            } else if (!snapshot.hasData || snapshot.data!.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 200),
                  Center(
                    child: Text(
                      '还没有记录，点击右下角按钮添加',
                      style: TextStyle(fontSize: 16, color: Colors.grey),
                    ),
                  ),
                ],
              );
            }

            final records = snapshot.data!;

            return ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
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
                    title: Text(
                      record.adversity,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 4),
                        // Only show timestamp, E is removed as requested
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
                          builder: (context) => DetailScreen(record: record),
                        ),
                      );
                      if (result == true) {
                        _refreshRecords();
                      }
                    },
                    // onLongPress: () => _deleteRecord(record), // Removed in favor of slide action
                  ),
                ),
              );
            },
          );
        },
      ),
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'cognitive_diary_fab',
        tooltip: '添加',
        onPressed: () async {
          final result = await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => const InputScreen(),
            ),
          );
          if (result == true) {
            _refreshRecords();
          }
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}
