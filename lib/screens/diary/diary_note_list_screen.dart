import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:intl/intl.dart';
import '../../db/database_helper.dart';
import '../../models/diary_folder.dart';
import '../../models/diary_note.dart';
import 'diary_editor_screen.dart';

class DiaryNoteListScreen extends StatefulWidget {
  final DiaryFolder folder;

  const DiaryNoteListScreen({Key? key, required this.folder}) : super(key: key);

  @override
  State<DiaryNoteListScreen> createState() => _DiaryNoteListScreenState();
}

class _DiaryNoteListScreenState extends State<DiaryNoteListScreen> {
  List<DiaryNote> _notes = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _refreshNotes();
  }

  Future<void> _refreshNotes() async {
    setState(() => _isLoading = true);
    // readDiaryNotes now returns sorted by is_pinned DESC, sort_order ASC
    var notes = await DatabaseHelper.instance.readDiaryNotes(widget.folder.id!);
    
    setState(() {
      _notes = notes;
      _isLoading = false;
    });
  }

  void _onReorder(int oldIndex, int newIndex) {
    setState(() {
      if (newIndex > oldIndex) newIndex -= 1;
      final item = _notes.removeAt(oldIndex);
      _notes.insert(newIndex, item);
    });
    // Update order in DB
    DatabaseHelper.instance.updateDiaryNotesOrder(_notes);
  }

  Future<void> _togglePin(DiaryNote note) async {
    final updatedNote = DiaryNote(
      id: note.id,
      folderId: note.folderId,
      title: note.title,
      content: note.content,
      createdAt: note.createdAt,
      updatedAt: note.updatedAt,
      isPinned: !note.isPinned,
    );
    
    await DatabaseHelper.instance.updateDiaryNote(updatedNote);
    _refreshNotes();
  }

  Future<void> _addNote() async {
    final result = await Navigator.push(
      context, 
      MaterialPageRoute(
        builder: (context) => DiaryEditorScreen(folderId: widget.folder.id!),
      ),
    );
    
    // Update UI immediately with the latest data from memory
    if (result != null && result is DiaryNote) {
      setState(() {
        _notes.insert(0, result);
      });
    }
    
    // Refresh from database in background to ensure consistency
    _refreshNotes();
  }

  Future<void> _editNote(DiaryNote note) async {
    final result = await Navigator.push(
      context, 
      MaterialPageRoute(
        builder: (context) => DiaryEditorScreen(
          folderId: widget.folder.id!,
          note: note,
        ),
      ),
    );
    
    // Update UI immediately with the latest data from memory
    if (result != null && result is DiaryNote) {
      setState(() {
        final index = _notes.indexWhere((n) => n.id == note.id);
        if (index != -1) {
          _notes[index] = result;
        }
      });
    }
    
    // Refresh from database in background to ensure consistency
    _refreshNotes();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.folder.name),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _notes.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.note_alt_outlined, size: 64, color: Colors.grey),
                      const SizedBox(height: 16),
                      const Text('暂无笔记', style: TextStyle(color: Colors.grey)),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _addNote,
                        child: const Text('新建笔记'),
                      ),
                    ],
                  ),
                )
              : ReorderableListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount: _notes.length,
                  onReorder: _onReorder,
                  proxyDecorator: (child, index, animation) {
                    return AnimatedBuilder(
                      animation: animation,
                      builder: (BuildContext context, Widget? child) {
                        final double animValue = Curves.easeInOut.transform(animation.value);
                        final double elevation = lerpDouble(0, 6, animValue)!;
                        return Material(
                          elevation: elevation,
                          color: Colors.transparent,
                          shadowColor: Colors.black12,
                          child: child,
                        );
                      },
                      child: child,
                    );
                  },
                  itemBuilder: (context, index) {
                    final note = _notes[index];
                    // Derive title from content if empty (though logic below should ensure title)
                    final displayTitle = note.title.isNotEmpty ? note.title : '无标题';
                    // Preview content (after title line)
                    final contentLines = note.content.split('\n');
                    final preview = contentLines.length > 1 
                        ? contentLines.sublist(1).join('\n').trim() 
                        : '';
                    
                    return Card(
                      key: Key(note.id.toString()), // Important for ReorderableListView
                      elevation: 2,
                      margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                      color: note.isPinned ? const Color(0xFF2C2C2E) : null, // Same as person list
                      clipBehavior: Clip.antiAlias,
                      child: Slidable(
                        key: Key('slidable_${note.id}'), // Different key for Slidable
                        endActionPane: ActionPane(
                          motion: const DrawerMotion(),
                          extentRatio: 0.5, // Increased to fit 2 actions
                          children: [
                            SlidableAction(
                              onPressed: (context) => _togglePin(note),
                              backgroundColor: const Color(0xFF616161), // Neutral grey for pin
                              foregroundColor: Colors.white,
                              icon: note.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
                              label: note.isPinned ? '取消置顶' : '置顶',
                            ),
                            SlidableAction(
                              onPressed: (context) async {
                                final confirm = await showCupertinoDialog<bool>(
                                  context: context,
                                  builder: (context) => CupertinoAlertDialog(
                                    title: const Text('删除笔记'),
                                    content: const Text('确定要删除这条笔记吗？'),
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
                                  await DatabaseHelper.instance.deleteDiaryNote(note.id!);
                                  _refreshNotes();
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
                          title: Text(
                            displayTitle,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (preview.isNotEmpty)
                                Text(
                                  preview,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.grey),
                                ),
                              const SizedBox(height: 4),
                              Text(
                                '${DateFormat('yyyy/MM/dd').format(DateTime.parse(note.updatedAt))}  ${DateFormat('HH:mm').format(DateTime.parse(note.updatedAt))}',
                                style: const TextStyle(fontSize: 12, color: Colors.grey),
                              ),
                            ],
                          ),
                          trailing: null,
                          onTap: () => _editNote(note),
                        ),
                      ),
                    );
                  },
                ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add_note_fab',
        onPressed: _addNote,
        child: const Icon(Icons.edit),
        tooltip: '新建笔记',
      ),
    );
  }
}
