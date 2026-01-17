

import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import '../../db/database_helper.dart';
import '../../models/person_profile.dart';
import 'person_detail_screen.dart';
import '../generic_input_screen.dart';

class PersonListScreen extends StatefulWidget {
  final VoidCallback? onSearchTap;
  
  const PersonListScreen({Key? key, this.onSearchTap}) : super(key: key);

  @override
  State<PersonListScreen> createState() => PersonListScreenState();
}

class PersonListScreenState extends State<PersonListScreen> {
  List<PersonProfile> _personList = [];
  List<PersonProfile> _filteredList = [];
  bool _isLoading = true;
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_filterList);
    _refreshList();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _filterList() {
    final query = _searchController.text.toLowerCase();
    if (query.isEmpty) {
      setState(() {
        _filteredList = List.from(_personList);
      });
    } else {
      setState(() {
        _filteredList = _personList.where((person) {
          return person.name.toLowerCase().contains(query);
        }).toList();
      });
    }
  }

  // Public method to toggle search mode
  void toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) {
        _searchController.clear();
      }
    });
  }

  Future<void> _refreshList() async {
    setState(() => _isLoading = true);
    final list = await DatabaseHelper.instance.readAllPersonProfiles(
      orderBy: 'is_pinned DESC, created_at DESC',
    );
    setState(() {
      _personList = list;
      _filteredList = List.from(list);
      _isLoading = false;
    });
  }

  void _onReorder(int oldIndex, int newIndex) async {
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    
    // Prevent reordering between pinned and unpinned items if needed,
    // or just let the user drag and drop, but we need to handle the state carefully.
    // For simplicity, if we have pinned items, reordering might be tricky if we want to keep pinned at top.
    // A simple approach is: if user moves an item, we update sort_order. 
    // BUT if we are strictly sorting by is_pinned DESC first, then moving an unpinned item to the pinned area 
    // won't make it pinned automatically unless we code it that way.
    // However, ReorderableListView with mixed pinned/unpinned items sorted by a query is complex.
    // To keep it simple and robust:
    // 1. We only allow reordering within the same group (pinned or unpinned).
    // OR 2. We just update sort_order and let the query sort it out (which might make items "jump" back if they cross the boundary).
    
    // Let's go with a robust approach: 
    // If the item being moved is pinned, it stays pinned. If unpinned, stays unpinned.
    // We update the list locally.
    
    final PersonProfile item = _personList.removeAt(oldIndex);
    setState(() {
      _personList.insert(newIndex, item);
    });
    
    // Update order in database
    // We need to be careful here. If we just update sort_order based on the new index in the full list,
    // it should work fine because we query by 'is_pinned DESC, sort_order ASC'.
    // So the sort_order acts as a secondary sort key.
    
    await DatabaseHelper.instance.updatePersonProfilesOrder(_personList);
  }

  Future<void> _togglePin(PersonProfile person) async {
    final updatedPerson = PersonProfile(
      id: person.id,
      name: person.name,
      selfExpectations: person.selfExpectations,
      createdAt: person.createdAt,
      updatedAt: person.updatedAt,
      sortOrder: person.sortOrder,
      isPinned: !person.isPinned,
      tagColor: person.tagColor,
    );
    
    await DatabaseHelper.instance.updatePersonProfile(updatedPerson);
    _refreshList();
  }

  Future<void> _updateTagColor(PersonProfile person, int? colorValue) async {
    final updatedPerson = PersonProfile(
      id: person.id,
      name: person.name,
      selfExpectations: person.selfExpectations,
      createdAt: person.createdAt,
      updatedAt: person.updatedAt,
      sortOrder: person.sortOrder,
      isPinned: person.isPinned,
      tagColor: colorValue,
    );
    
    await DatabaseHelper.instance.updatePersonProfile(updatedPerson);
    _refreshList();
  }


  void _showColorPicker(PersonProfile person) {
    showCupertinoModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) {
        final List<Color?> colors = [
          null, // Default/None
          Colors.red,
          Colors.orange,
          Colors.yellow,
          Colors.green,
          Colors.blue,
          Colors.indigo,
          Colors.purple,
          Colors.pink,
          Colors.brown,
          Colors.grey,
        ];

        return Container(
          height: 200,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '选择标签颜色',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 6,
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 16,
                  ),
                  itemCount: colors.length,
                  itemBuilder: (context, index) {
                    final color = colors[index];
                    final isSelected = person.tagColor == color?.value;
                    
                    return GestureDetector(
                      onTap: () {
                        _updateTagColor(person, color?.value);
                        Navigator.pop(context);
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: color ?? Colors.transparent,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isSelected ? Colors.white : (color == null ? Colors.grey : Colors.transparent),
                            width: isSelected ? 3 : 1,
                          ),
                        ),
                        child: color == null 
                            ? const Icon(Icons.block, color: Colors.grey, size: 20)
                            : (isSelected ? const Icon(Icons.check, color: Colors.white, size: 20) : null),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _addNewPerson() async {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => GenericInputScreen(
          title: '新增人员',
          label: '姓名',
          hint: '输入人员姓名',
          onSave: (name) async {
            if (name.isNotEmpty) {
              final newPerson = PersonProfile(
                name: name,
                createdAt: DateTime.now().toIso8601String(),
                updatedAt: DateTime.now().toIso8601String(),
              );
              
              final id = await DatabaseHelper.instance.createPersonProfile(newPerson);
              
              // Navigate to detail screen immediately
              if (mounted) {
                final createdPerson = PersonProfile(
                  id: id,
                  name: newPerson.name,
                  createdAt: newPerson.createdAt,
                  updatedAt: newPerson.updatedAt,
                );
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => PersonDetailScreen(person: createdPerson),
                  ),
                ).then((_) => _refreshList());
              }
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final displayList = _filteredList;
    
    return Scaffold(
      body: Column(
        children: [
          if (_isSearching) _buildSearchBar(),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : displayList.isEmpty
                    ? Center(
                        child: Text(
                          _searchController.text.isEmpty
                              ? '暂无人员档案，点击右下角添加'
                              : '未找到匹配的人员',
                          style: const TextStyle(color: Colors.grey),
                        ),
                      )
                    : ReorderableListView.builder(
                        itemCount: displayList.length,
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
                          final person = displayList[index];
                          return Card(
                            key: Key(person.id.toString()),
                            margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                            clipBehavior: Clip.antiAlias,
                            color: person.isPinned ? const Color(0xFF2C2C2E) : null,
                            child: Slidable(
                              endActionPane: ActionPane(
                                motion: const DrawerMotion(),
                                extentRatio: 0.7,
                                children: [
                                  SlidableAction(
                                    onPressed: (context) => _togglePin(person),
                                    backgroundColor: const Color(0xFF616161),
                                    foregroundColor: Colors.white,
                                    icon: person.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
                                    label: person.isPinned ? '取消置顶' : '置顶',
                                  ),
                                  SlidableAction(
                                    onPressed: (context) => _showColorPicker(person),
                                    backgroundColor: Colors.blue,
                                    foregroundColor: Colors.white,
                                    icon: Icons.color_lens,
                                    label: '标签',
                                  ),
                                  SlidableAction(
                                    onPressed: (context) async {
                                      final confirm = await showCupertinoDialog<bool>(
                                        context: context,
                                        builder: (context) => CupertinoAlertDialog(
                                          title: const Text('确认删除'),
                                          content: Text('确定要删除 "${person.name}" 的所有档案吗？此操作不可恢复。'),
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
                                        await DatabaseHelper.instance.deletePersonProfile(person.id!);
                                        _refreshList();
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
                                leading: CircleAvatar(
                                  backgroundColor: person.tagColor != null ? Color(person.tagColor!) : null,
                                  foregroundColor: person.tagColor != null ? Colors.white : null,
                                  child: Text(person.name.substring(0, 1)),
                                ),
                                title: Text(person.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text('上次更新: ${person.updatedAt.split('T')[0]}'),
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => PersonDetailScreen(person: person),
                                    ),
                                  ).then((_) => _refreshList());
                                },
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
      floatingActionButton: _isSearching
          ? null
          : FloatingActionButton(
              heroTag: 'person_fab',
              onPressed: _addNewPerson,
              child: const Icon(Icons.add),
            ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        border: Border(
          bottom: BorderSide(
            color: Colors.grey.withOpacity(0.2),
            width: 0.5,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF2C2C2E),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(Icons.search, color: Colors.grey, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: '搜索人员',
                        border: InputBorder.none,
                        hintStyle: TextStyle(color: Colors.grey),
                      ),
                      style: const TextStyle(fontSize: 17),
                    ),
                  ),
                  if (_searchController.text.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.clear, color: Colors.grey, size: 20),
                      onPressed: () {
                        _searchController.clear();
                      },
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () {
              setState(() {
                _isSearching = false;
                _searchController.clear();
              });
            },
            child: const Text('取消'),
          ),
        ],
      ),
    );
  }
}
