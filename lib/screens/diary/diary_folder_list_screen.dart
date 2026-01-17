import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:intl/intl.dart';
import '../../db/database_helper.dart';
import '../../models/diary_folder.dart';
import 'diary_note_list_screen.dart';
import '../generic_input_screen.dart';

class DiaryFolderListScreen extends StatefulWidget {
  const DiaryFolderListScreen({Key? key}) : super(key: key);

  @override
  State<DiaryFolderListScreen> createState() => _DiaryFolderListScreenState();
}

class _DiaryFolderListScreenState extends State<DiaryFolderListScreen> {
  List<DiaryFolder> _folders = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _refreshFolders();
  }

  Future<void> _refreshFolders() async {
    setState(() => _isLoading = true);
    final folders = await DatabaseHelper.instance.readAllDiaryFolders();
    setState(() {
      _folders = folders;
      _isLoading = false;
    });
  }

  Future<void> _addFolder() async {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => GenericInputScreen(
          title: '新建文件夹',
          label: '文件夹名称',
          hint: '输入名称...',
          onSave: (name) async {
            if (name.isNotEmpty) {
              final folder = DiaryFolder(
                name: name,
                createdAt: DateTime.now().toIso8601String(),
                updatedAt: DateTime.now().toIso8601String(),
              );
              await DatabaseHelper.instance.createDiaryFolder(folder);
              _refreshFolders();
            }
          },
        ),
      ),
    );
  }

  Future<void> _editFolder(DiaryFolder folder) async {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => GenericInputScreen(
          title: '重命名文件夹',
          label: '文件夹名称',
          hint: '输入名称...',
          initialValue: folder.name,
          onSave: (name) async {
            if (name.isNotEmpty) {
              final updated = DiaryFolder(
                id: folder.id,
                name: name,
                createdAt: folder.createdAt,
                updatedAt: DateTime.now().toIso8601String(),
              );
              await DatabaseHelper.instance.updateDiaryFolder(updated);
              _refreshFolders();
            }
          },
        ),
      ),
    );
  }

  Future<void> _togglePin(DiaryFolder folder) async {
    final updated = DiaryFolder(
      id: folder.id,
      name: folder.name,
      createdAt: folder.createdAt,
      updatedAt: folder.updatedAt,
      isPinned: !folder.isPinned,
    );
    await DatabaseHelper.instance.updateDiaryFolder(updated);
    _refreshFolders();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('备忘录'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _folders.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.folder_open, size: 64, color: Colors.grey),
                      const SizedBox(height: 16),
                      const Text('暂无文件夹', style: TextStyle(color: Colors.grey)),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _addFolder,
                        child: const Text('新建文件夹'),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount: _folders.length,
                  itemBuilder: (context, index) {
                    final folder = _folders[index];
                    return Card(
                      elevation: 2,
                      margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                      color: folder.isPinned ? const Color(0xFF2C2C2E) : null,
                      clipBehavior: Clip.antiAlias,
                      child: Slidable(
                      key: Key(folder.id.toString()),
                      endActionPane: ActionPane(
                        motion: const ScrollMotion(),
                        children: [
                          SlidableAction(
                            onPressed: (context) => _togglePin(folder),
                            backgroundColor: const Color(0xFF616161),
                            foregroundColor: Colors.white,
                            icon: folder.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
                            label: folder.isPinned ? '取消置顶' : '置顶',
                          ),
                          SlidableAction(
                            onPressed: (context) => _editFolder(folder),
                            backgroundColor: Colors.blue,
                            foregroundColor: Colors.white,
                            icon: Icons.edit,
                            label: '重命名',
                          ),
                          SlidableAction(
                            onPressed: (context) async {
                              final confirm = await showCupertinoDialog<bool>(
                                context: context,
                                builder: (context) => CupertinoAlertDialog(
                                  title: const Text('删除文件夹'),
                                  content: Text('确定要删除 "${folder.name}" 吗？文件夹内的所有笔记也将被删除。'),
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
                              if (confirm == true) {
                                await DatabaseHelper.instance.deleteDiaryFolder(folder.id!);
                                _refreshFolders();
                              }
                            },
                            backgroundColor: Colors.red,
                            foregroundColor: Colors.white,
                            icon: Icons.delete,
                            label: '删除',
                          ),
                        ],
                      ),
                      child: ListTile(
                        leading: Icon(Icons.folder_special, color: Theme.of(context).colorScheme.secondary, size: 32),
                        title: Text(folder.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(
                          DateFormat('yyyy/MM/dd').format(DateTime.parse(folder.updatedAt)),
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => DiaryNoteListScreen(folder: folder),
                            ),
                          ).then((_) async {
                            await Future.delayed(const Duration(milliseconds: 300));
                            _refreshFolders();
                          });
                        },
                      ),
                    ),
                  );
                  },
                ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add_folder_fab',
        onPressed: _addFolder,
        child: const Icon(Icons.add),
        tooltip: '新建文件夹',
      ),
    );
  }
}
