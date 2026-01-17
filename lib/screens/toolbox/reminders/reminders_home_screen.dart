import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import '../../../db/database_helper.dart';
import '../../../models/reminder_list.dart';
import '../../../models/reminder.dart';
import '../../../services/badge_service.dart';
import 'reminder_list_screen.dart';
import 'reminder_list_edit_screen.dart';
import 'reminder_edit_screen.dart';

class RemindersHomeScreen extends StatefulWidget {
  const RemindersHomeScreen({Key? key}) : super(key: key);

  @override
  State<RemindersHomeScreen> createState() => _RemindersHomeScreenState();
}

class _RemindersHomeScreenState extends State<RemindersHomeScreen> {
  List<ReminderList> _userLists = [];
  Map<String, int> _smartCounts = {
    'today': 0,
    'scheduled': 0,
    'all': 0,
    'flagged': 0,
    'completed': 0,
  };
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _refreshData();
  }

  Future<void> _refreshData() async {
    setState(() => _isLoading = true);
    
    // Fetch lists
    final lists = await DatabaseHelper.instance.readAllReminderLists();
    
    // Fetch counts
    final allReminders = await DatabaseHelper.instance.readAllReminders();
    final today = DateTime.now();
    final endOfToday = DateTime(today.year, today.month, today.day, 23, 59, 59);
    
    int todayCount = 0;
    int scheduledCount = 0;
    int flaggedCount = 0;
    int completedCount = 0;

    for (var r in allReminders) {
      if (r.isCompleted) {
        completedCount++;
      } else {
        if (r.isFlagged) flaggedCount++;
        if (r.dueDate != null) {
          scheduledCount++;
          final due = DateTime.parse(r.dueDate!);
          if (!due.isAfter(endOfToday)) {
            todayCount++;
          }
        }
      }
    }

    final allCount = allReminders.length;

    // Update app badge count
    await BadgeService().updateBadge();

    if (mounted) {
      setState(() {
        _userLists = lists;
        _smartCounts = {
          'today': todayCount,
          'scheduled': scheduledCount,
          'all': allCount,
          'flagged': flaggedCount,
          'completed': completedCount,
        };
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('提醒事项'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.more_horiz),
            onPressed: _showActionsPopup,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _buildSmartListsGrid(),
                      const SizedBox(height: 24),
                      const Padding(
                        padding: EdgeInsets.only(left: 16, bottom: 8),
                        child: Text(
                          '我的列表',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      _buildUserLists(),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          await showCupertinoModalBottomSheet(
            context: context,
            backgroundColor: Colors.transparent,
            expand: true,
            builder: (context) => const ReminderEditScreen(),
          );
          _refreshData();
        },
        child: const Icon(Icons.add),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
    );
  }

  void _showActionsPopup() {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'reminder-actions',
      barrierColor: Colors.transparent, // no dim background
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        return Stack(
          children: [
            // Tap outside to dismiss, but keep background fully visible
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => Navigator.of(dialogContext).pop(),
                child: Container(),
              ),
            ),
            Positioned(
              top: MediaQuery.of(dialogContext).padding.top + kToolbarHeight + 4,
              right: 8,
              child: _buildTopActionsBar(),
            ),
          ],
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.9, end: 1.0).animate(curved),
            alignment: Alignment.topRight,
            child: child,
          ),
        );
      },
    );
  }

   Widget _buildTopActionsBar() {
    const radius = 24.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          width: 220,
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF1C1C1E).withOpacity(0.7),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: Colors.white.withOpacity(0.12)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildActionRow(
                icon: Icons.search,
                label: '搜索',
                onTap: () async {
                  Navigator.of(context).pop();
                  await showSearch(
                    context: context,
                    delegate: ReminderSearchDelegate(onUpdated: _refreshData),
                  );
                },
              ),
              const Divider(height: 1, color: Colors.white10, indent: 16, endIndent: 16),
              _buildActionRow(
                icon: Icons.playlist_add,
                label: '新列表',
                onTap: () async {
                  Navigator.of(context).pop();
                  await showCupertinoModalBottomSheet(
                    context: context,
                    backgroundColor: Colors.transparent,
                    expand: true,
                    builder: (context) => const ReminderListEditScreen(),
                  );
                  _refreshData();
                },
              ),
              const Divider(height: 1, color: Colors.white10, indent: 16, endIndent: 16),
              _buildActionRow(
                icon: Icons.reorder,
                label: '编辑列表顺序',
                onTap: () async {
                  Navigator.of(context).pop();
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const ReminderListsOrderScreen(),
                    ),
                  );
                  _refreshData();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
  
   Widget _buildActionRow({required IconData icon, required String label, required VoidCallback onTap}) {
     return GestureDetector(
       behavior: HitTestBehavior.opaque,
       onTap: onTap,
       child: Padding(
         padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
         child: Row(
           children: [
             Icon(icon, size: 18, color: Colors.white),
             const SizedBox(width: 12),
             Expanded(
               child: Text(
                 label,
                 style: const TextStyle(color: Colors.white, fontSize: 16),
               ),
             ),
           ],
         ),
       ),
     );
   }
  
  

  Widget _buildSmartListsGrid() {
    const spacing = 12.0;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildSmartListCard(
                '今天',
                Icons.calendar_today,
                Colors.blue,
                _smartCounts['today'] ?? 0,
                type: 'today',
              ),
            ),
            const SizedBox(width: spacing),
            Expanded(
              child: _buildSmartListCard(
                '计划',
                Icons.calendar_month,
                Colors.red,
                _smartCounts['scheduled'] ?? 0,
                type: 'scheduled',
              ),
            ),
          ],
        ),
        const SizedBox(height: spacing),
        Row(
          children: [
            Expanded(
              child: _buildSmartListCard(
                '全部',
                Icons.inbox,
                Colors.grey,
                _smartCounts['all'] ?? 0,
                type: 'all',
              ),
            ),
            const SizedBox(width: spacing),
            Expanded(
              child: _buildSmartListCard(
                '旗标',
                Icons.flag,
                Colors.orange,
                _smartCounts['flagged'] ?? 0,
                type: 'flagged',
              ),
            ),
          ],
        ),
        const SizedBox(height: spacing),
        Row(
          children: [
            Expanded(
              child: _buildSmartListCard(
                '完成',
                Icons.check,
                Colors.grey,
                _smartCounts['completed'] ?? 0,
                type: 'completed',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSmartListCard(String title, IconData icon, Color color, int count, {required String type}) {
    final theme = Theme.of(context);
    Gradient gradient;
    Color textColor = Colors.white;
    Color iconBackgroundColor;

    switch (type) {
      case 'today':
        gradient = const LinearGradient(
          colors: [Color(0xFF60A5FA), Color(0xFF3B82F6)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        );
        iconBackgroundColor = Colors.white.withOpacity(0.25);
        break;
      case 'scheduled':
        gradient = const LinearGradient(
          colors: [Color(0xFFFCA5A5), Color(0xFFF97373)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        );
        iconBackgroundColor = Colors.white.withOpacity(0.25);
        break;
      case 'all':
        gradient = const LinearGradient(
          colors: [Color(0xFF4B5563), Color(0xFF111827)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        );
        iconBackgroundColor = Colors.white.withOpacity(0.20);
        break;
      case 'flagged':
        gradient = const LinearGradient(
          colors: [Color(0xFFFCD34D), Color(0xFFF97316)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        );
        iconBackgroundColor = Colors.white.withOpacity(0.25);
        break;
      case 'completed':
        gradient = const LinearGradient(
          colors: [Color(0xFF9CA3AF), Color(0xFF6B7280)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        );
        iconBackgroundColor = Colors.white.withOpacity(0.20);
        break;
      default:
        gradient = LinearGradient(
          colors: [
            theme.colorScheme.surface,
            theme.colorScheme.surface,
          ],
        );
        iconBackgroundColor = theme.colorScheme.primary.withOpacity(0.2);
        textColor = theme.colorScheme.onSurface;
    }

    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => ReminderListScreen(type: type, title: title),
          ),
        ).then((_) => _refreshData());
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: iconBackgroundColor,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: textColor, size: 20),
                ),
                Text(
                  count.toString(),
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
              ],
            ),
            Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUserLists() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(16),
      ),
      child: _userLists.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                child: Text(
                  '暂无列表',
                  style: TextStyle(color: Colors.grey),
                ),
              ),
            )
          : ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              itemCount: _userLists.length,
              separatorBuilder: (ctx, i) => const Divider(
                height: 1,
                thickness: 0.5,
                color: Color(0xFF2C2C2E),
                indent: 56,
                endIndent: 16,
              ),
              itemBuilder: (context, index) {
                final list = _userLists[index];
                return _buildUserListTile(list);
              },
            ),
    );
  }

  Widget _buildUserListTile(ReminderList list) {
    // Count reminders in this list
    return FutureBuilder<int>(
      future: _getListReminderCount(list.id!),
      builder: (context, snapshot) {
        final count = snapshot.data ?? 0;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => ReminderListScreen(reminderList: list),
              ),
            ).then((_) => _refreshData());
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Color(list.color),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    IconData(list.icon, fontFamily: 'MaterialIcons'),
                    color: Colors.white,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    list.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                    ),
                  ),
                ),
                Text(
                  count.toString(),
                  style: const TextStyle(
                    color: Colors.grey,
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.chevron_right,
                  color: Colors.grey,
                  size: 20,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<int> _getListReminderCount(int listId) async {
    final reminders = await DatabaseHelper.instance.readReminders(listId: listId, isCompleted: false);
    return reminders.length;
  }


  Widget _buildBottomBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: Theme.of(context).colorScheme.surface, // Match background
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          TextButton.icon(
            onPressed: () async {
              // Create new reminder (without specific list context, maybe prompt or default)
              // For MVP, create in default list or prompt list selection.
              // Let's open ReminderEditScreen with list selection enabled.
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const ReminderEditScreen(),
                ),
              );
              _refreshData();
            },
            icon: const Icon(Icons.add_circle, size: 28),
            label: const Text('新提醒', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ),
          TextButton(
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const ReminderListEditScreen(),
                ),
              );
              _refreshData();
            },
            child: const Text('添加列表', style: TextStyle(fontSize: 18)),
          ),
        ],
      ),
    );
  }
}

class ReminderSearchDelegate extends SearchDelegate<Reminder?> {
  final VoidCallback onUpdated;

  ReminderSearchDelegate({required this.onUpdated});

  @override
  String? get searchFieldLabel => '搜索提醒';

  Future<List<Reminder>> _search(String query) async {
    if (query.trim().isEmpty) return [];
    final all = await DatabaseHelper.instance.readAllReminders();
    final lower = query.toLowerCase();
    return all.where((r) {
      final inTitle = r.title.toLowerCase().contains(lower);
      final inNotes = (r.notes ?? '').toLowerCase().contains(lower);
      return inTitle || inNotes;
    }).toList();
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    return _buildResultsView();
  }

  @override
  Widget buildResults(BuildContext context) {
    return _buildResultsView();
  }

  Widget _buildResultsView() {
    return FutureBuilder<List<Reminder>>(
      future: _search(query),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final results = snapshot.data!;
        if (results.isEmpty) {
          return const Center(child: Text('没有匹配的提醒'));
        }
        return ListView.builder(
          itemCount: results.length,
          itemBuilder: (context, index) {
            final r = results[index];
            return ListTile(
              title: Text(r.title),
              subtitle: r.notes != null && r.notes!.isNotEmpty
                  ? Text(r.notes!)
                  : null,
              onTap: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => ReminderEditScreen(reminder: r),
                  ),
                );
                onUpdated();
                close(context, null);
              },
            );
          },
        );
      },
    );
  }

  @override
  List<Widget>? buildActions(BuildContext context) {
    return [
      if (query.isNotEmpty)
        IconButton(
          icon: const Icon(Icons.clear),
          onPressed: () {
            query = '';
            showSuggestions(context);
          },
        ),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () => close(context, null),
    );
  }
}

class ReminderListsOrderScreen extends StatefulWidget {
  const ReminderListsOrderScreen({Key? key}) : super(key: key);

  @override
  State<ReminderListsOrderScreen> createState() => _ReminderListsOrderScreenState();
}

class _ReminderListsOrderScreenState extends State<ReminderListsOrderScreen> {
  List<ReminderList> _lists = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final lists = await DatabaseHelper.instance.readAllReminderLists();
    setState(() {
      _lists = List.from(lists);
      _isLoading = false;
    });
  }

  Future<void> _saveOrder() async {
    await DatabaseHelper.instance.updateReminderListsOrder(_lists);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('编辑列表'),
        actions: [
          TextButton(
            onPressed: _saveOrder,
            child: const Text('完成', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ReorderableListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 16),
              itemCount: _lists.length,
              onReorder: (oldIndex, newIndex) {
                setState(() {
                  if (newIndex > oldIndex) newIndex -= 1;
                  final item = _lists.removeAt(oldIndex);
                  _lists.insert(newIndex, item);
                });
              },
              itemBuilder: (context, index) {
                final list = _lists[index];
                return ListTile(
                  key: ValueKey(list.id ?? index),
                  leading: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Color(list.color),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      IconData(list.icon, fontFamily: 'MaterialIcons'),
                      color: Colors.white,
                      size: 16,
                    ),
                  ),
                  title: Text(list.name),
                  trailing: const Icon(Icons.reorder),
                );
              },
            ),
    );
  }
}
