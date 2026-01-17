import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:intl/intl.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import 'package:pull_down_button/pull_down_button.dart';
import '../../../db/database_helper.dart';
import '../../../models/reminder_list.dart';
import '../../../models/reminder.dart';
import '../../../services/notification_service.dart';
import '../../../services/badge_service.dart';
import 'reminder_edit_screen.dart';

class ReminderListScreen extends StatefulWidget {
  final ReminderList? reminderList;
  final String? type; // 'today', 'scheduled', 'all', 'flagged', 'completed'
  final String? title;

  const ReminderListScreen({
    Key? key,
    this.reminderList,
    this.type,
    this.title,
  }) : super(key: key);

  @override
  State<ReminderListScreen> createState() => _ReminderListScreenState();
}

class _ReminderListScreenState extends State<ReminderListScreen> with TickerProviderStateMixin {
  List<Reminder> _reminders = [];
  bool _isLoading = true;
  bool _showCompleted = false;
  static const String _showCompletedKey = 'show_completed_';

  @override
  void initState() {
    super.initState();
    // For 'completed' type, always show completed items
    if (widget.type == 'completed') {
      _showCompleted = true;
    }
    _loadShowCompletedPreference();
    _refreshList();
  }

  Future<void> _loadShowCompletedPreference() async {
    // For now, we'll use a simple in-memory state
    // In a production app, you'd use SharedPreferences or similar
  }

  Future<void> _refreshList() async {
    setState(() => _isLoading = true);
    
    List<Reminder> list = [];
    if (widget.reminderList != null) {
      list = await DatabaseHelper.instance.readReminders(listId: widget.reminderList!.id);
    } else if (widget.type != null) {
      if (widget.type == 'all') {
        list = await DatabaseHelper.instance.readAllReminders();
      } else if (widget.type == 'today') {
        final now = DateTime.now();
        final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59);
        list = await DatabaseHelper.instance.readReminders(dueBefore: endOfToday);
      } else if (widget.type == 'scheduled') {
        // Simple fetch all and filter for MVP
        final all = await DatabaseHelper.instance.readAllReminders();
        list = all.where((r) => r.dueDate != null).toList();
      } else if (widget.type == 'flagged') {
        list = await DatabaseHelper.instance.readReminders(isFlagged: true);
      } else if (widget.type == 'completed') {
        list = await DatabaseHelper.instance.readReminders(isCompleted: true);
      }
    }

    // Sort reminders based on list type
    _sortReminders(list);

    if (mounted) {
      setState(() {
        _reminders = list;
        _isLoading = false;
      });
    }
  }

  void _sortReminders(List<Reminder> reminders) {
    if (widget.type == 'today') {
      // Today: Sort by due date ASCENDING (earliest first)
      // Items without date go to the end
      reminders.sort((a, b) {
        if (a.dueDate == null && b.dueDate == null) return 0;
        if (a.dueDate == null) return 1; // a goes after b
        if (b.dueDate == null) return -1; // b goes after a
        return DateTime.parse(a.dueDate!).compareTo(DateTime.parse(b.dueDate!));
      });
    } else if (widget.type == 'all' || widget.type == 'scheduled' || widget.type == 'flagged') {
      // All/Scheduled/Flagged: Sort by due date DESCENDING (latest first)
      // Items without date go to the end
      reminders.sort((a, b) {
        if (a.dueDate == null && b.dueDate == null) return 0;
        if (a.dueDate == null) return 1; // a goes after b
        if (b.dueDate == null) return -1; // b goes after a
        return DateTime.parse(b.dueDate!).compareTo(DateTime.parse(a.dueDate!));
      });
    }
    // For other types (custom lists, completed), keep default order (by creation time)
  }

  Future<void> _toggleComplete(Reminder reminder) async {
    final now = DateTime.now();
    final updated = Reminder(
      id: reminder.id,
      listId: reminder.listId,
      title: reminder.title,
      notes: reminder.notes,
      isCompleted: !reminder.isCompleted,
      dueDate: reminder.dueDate,
      isFlagged: reminder.isFlagged,
      priority: reminder.priority,
      recurrenceRule: reminder.recurrenceRule,
      notifyBeforeMinutes: reminder.notifyBeforeMinutes,
      createdAt: reminder.createdAt,
      updatedAt: now.toIso8601String(),
      completedAt: !reminder.isCompleted ? now.toIso8601String() : null, // Set completedAt when marking as completed
    );
    await DatabaseHelper.instance.updateReminder(updated);
    
    // Cancel notification when marked as completed, reschedule when uncompleted
    if (reminder.id != null) {
      if (updated.isCompleted) {
        await NotificationService().cancelNotification(reminder.id!);
      } else {
        await NotificationService().scheduleReminderNotification(updated);
      }
    }
    
    // Update app badge count
    await BadgeService().updateBadge();
    
    _refreshList();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.reminderList?.name ?? widget.title ?? '列表';
    final color = widget.reminderList != null ? Color(widget.reminderList!.color) : const Color(0xFF0A84FF);
    
    final incomplete = _reminders.where((r) => !r.isCompleted).toList();
    final completed = _reminders.where((r) => r.isCompleted).toList();
    
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: Stack(
        children: [
          // Scrollable content
          CustomScrollView(
            slivers: [
              // Space for fixed navigation bar
              SliverToBoxAdapter(
                child: SizedBox(height: MediaQuery.of(context).padding.top + 60),
              ),
              // Title section (scrollable)
              SliverToBoxAdapter(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.only(left: 24, right: 24, top: 8, bottom: 16),
                  child: Row(
                    children: [
                      if (widget.reminderList != null) ...[
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            IconData(widget.reminderList!.icon, fontFamily: 'MaterialIcons'),
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 34,
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Content section
              _isLoading
                  ? const SliverFillRemaining(
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : widget.type == 'completed'
                      ? _buildCompletedList(color) // Special layout for completed list
                      : SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          sliver: SliverList(
                            delegate: SliverChildListDelegate([
                              if (incomplete.isEmpty && completed.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.only(top: 100),
                                  child: Center(
                                    child: Column(
                                      children: [
                                        Icon(Icons.check_circle_outline, size: 64, color: Color(0xFF636366)),
                                        SizedBox(height: 16),
                                        Text('没有提醒', style: TextStyle(color: Color(0xFF8E8E93), fontSize: 17)),
                                      ],
                                    ),
                                  ),
                                ),
                              ...incomplete.map((r) => _buildReminderTile(r, color)),
                              if (_showCompleted && completed.isNotEmpty) ...[
                                const SizedBox(height: 24),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                                  child: Text(
                                    '已完成 (${completed.length})',
                                    style: const TextStyle(color: Color(0xFF8E8E93), fontWeight: FontWeight.w600, fontSize: 15),
                                  ),
                                ),
                                ...completed.map((r) => _buildReminderTile(r, color)),
                              ],
                              const SizedBox(height: 80),
                            ]),
                          ),
                        ),
            ],
          ),
          // Fixed navigation bar at top
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: Container(
                  padding: EdgeInsets.only(
                    top: MediaQuery.of(context).padding.top + 8,
                    left: 8,
                    right: 8,
                    bottom: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF000000).withValues(alpha: 0.8),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Back button
                      GestureDetector(
                        onTap: () => Navigator.pop(context),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1C1C1E),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 20),
                        ),
                      ),
                      // More button - only show for user lists, not for 'completed' type
                      // For 'completed' type, show empty placeholder to maintain layout symmetry
                      if (widget.type != 'completed')
                        PullDownButton(
                          itemBuilder: (context) => [
                            PullDownMenuItem(
                              title: _showCompleted ? '隐藏已完成项目' : '显示已完成项目',
                              icon: _showCompleted ? CupertinoIcons.eye_slash : CupertinoIcons.eye,
                              onTap: () {
                                setState(() => _showCompleted = !_showCompleted);
                              },
                            ),
                            const PullDownMenuDivider.large(),
                            PullDownMenuItem(
                              title: '删除列表',
                              icon: CupertinoIcons.delete,
                              isDestructive: true,
                              onTap: () {
                                _showDeleteConfirmation();
                              },
                            ),
                          ],
                          buttonBuilder: (context, showMenu) => GestureDetector(
                            onTap: showMenu,
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: const Color(0xFF1C1C1E),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.more_horiz, color: Colors.white, size: 24),
                            ),
                          ),
                        )
                      else
                        // Placeholder for 'completed' type to maintain symmetry
                        const SizedBox(width: 44, height: 44),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: widget.type == 'completed' ? null : FloatingActionButton(
        onPressed: () async {
          await showCupertinoModalBottomSheet(
            context: context,
            backgroundColor: Colors.transparent,
            expand: true,
            builder: (context) => ReminderEditScreen(
              initialListId: widget.reminderList?.id,
              isFromToday: widget.type == 'today',
            ),
          );
          _refreshList();
        },
        backgroundColor: color,
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }

  Widget _buildReminderTile(Reminder reminder, Color listColor) {
    final isPastDue = reminder.dueDate != null &&
        DateTime.parse(reminder.dueDate!).isBefore(DateTime.now()) &&
        !reminder.isCompleted;

    return GestureDetector(
      onTap: () async {
        await showCupertinoModalBottomSheet(
          context: context,
          backgroundColor: Colors.transparent,
          expand: true,
          builder: (context) => ReminderEditScreen(reminder: reminder),
        );
        _refreshList();
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(10),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: () => _toggleCompleteWithAnimation(reminder),
              child: AnimatedBuilder(
                animation: _getAnimationController(reminder.id),
                builder: (context, child) {
                  final animationValue = _getAnimationController(reminder.id).value;
                  final currentIcon = reminder.isCompleted ? Icons.check_circle : Icons.circle_outlined;
                  final currentColor = reminder.isCompleted ? listColor : const Color(0xFF636366);
                  
                  return Transform.scale(
                    scale: 1.0 + (0.3 * animationValue),
                    child: Container(
                      margin: const EdgeInsets.only(top: 2),
                      child: Icon(
                        currentIcon,
                        color: Color.lerp(currentColor, Colors.green, animationValue),
                        size: 22 + (8 * animationValue),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (reminder.priority > 0) ...[
                        Icon(
                          Icons.priority_high,
                          color: _getPriorityColor(reminder.priority),
                          size: 18,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: TextStyle(
                            color: reminder.isCompleted
                                ? const Color(0xFF636366)
                                : Colors.white,
                            fontSize: 17,
                            decoration: reminder.isCompleted
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                          child: Text(
                            reminder.title,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (reminder.notes != null && reminder.notes!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      reminder.notes!,
                      style: const TextStyle(
                        color: Color(0xFF8E8E93),
                        fontSize: 15,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  if (reminder.dueDate != null) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          Icons.calendar_today,
                          size: 12,
                          color: isPastDue ? Colors.red : const Color(0xFF8E8E93),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _formatDueDate(reminder.dueDate!),
                          style: TextStyle(
                            color: isPastDue ? Colors.red : const Color(0xFF8E8E93),
                            fontSize: 13,
                          ),
                        ),
                        if (reminder.recurrenceRule != null) ...[
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.repeat,
                            size: 12,
                            color: Color(0xFF8E8E93),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (reminder.isFlagged)
              const Padding(
                padding: EdgeInsets.only(left: 8, top: 2),
                child: Icon(
                  Icons.flag,
                  color: Color(0xFFFF9500),
                  size: 18,
                ),
              ),
          ],
        ),
      ),
    );
  }

  // Animation controllers map
  final Map<int?, AnimationController> _animationControllers = {};

  AnimationController _getAnimationController(int? reminderId) {
    if (!_animationControllers.containsKey(reminderId)) {
      _animationControllers[reminderId] = AnimationController(
        duration: const Duration(milliseconds: 300),
        vsync: this, // This is valid because _ReminderListScreenState extends State<ReminderListScreen>
      );
    }
    return _animationControllers[reminderId]!;
  }

  Future<void> _toggleCompleteWithAnimation(Reminder reminder) async {
    final controller = _getAnimationController(reminder.id);
    await controller.forward();
    
    // Wait for animation to complete before toggling
    await Future.delayed(const Duration(milliseconds: 100));
    
    await _toggleComplete(reminder);
    
    // Reset animation after toggle
    await controller.reverse();
  }

  Color _getPriorityColor(int priority) {
    switch (priority) {
      case 1:
        return const Color(0xFF8E8E93);
      case 2:
        return const Color(0xFFFF9500);
      case 3:
        return const Color(0xFFFF3B30);
      default:
        return Colors.transparent;
    }
  }

  String _formatDueDate(String dueDateStr) {
    final dueDate = DateTime.parse(dueDateStr);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final dateOnly = DateTime(dueDate.year, dueDate.month, dueDate.day);

    String dateText;
    if (dateOnly == today) {
      dateText = '今天';
    } else if (dateOnly == tomorrow) {
      dateText = '明天';
    } else {
      dateText = DateFormat('MM月dd日').format(dueDate);
    }

    final timeText = DateFormat('HH:mm').format(dueDate);
    return '$dateText $timeText';
  }

  void _showDeleteConfirmation() {
    showCupertinoDialog(
      context: context,
      barrierDismissible: true,
      builder: (BuildContext context) => CupertinoAlertDialog(
        title: const Text(
          '是否删除此列表？',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            '列表中的所有提醒都将被删除',
            style: TextStyle(
              fontSize: 13,
            ),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () async {
              Navigator.pop(context); // Close dialog first
              if (widget.reminderList?.id != null) {
                await DatabaseHelper.instance.deleteReminderList(widget.reminderList!.id!);
                if (mounted) {
                  Navigator.pop(context); // Go back to home
                }
              }
            },
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  /// Build the completed list with monthly grouping (reverse chronological order)
  Widget _buildCompletedList(Color color) {
    if (_reminders.isEmpty) {
      return const SliverFillRemaining(
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.check_circle_outline, size: 64, color: Color(0xFF636366)),
              SizedBox(height: 16),
              Text('没有已完成的提醒', style: TextStyle(color: Color(0xFF8E8E93), fontSize: 17)),
            ],
          ),
        ),
      );
    }

    // Group reminders by month (using completedAt or updatedAt as fallback)
    final Map<String, List<Reminder>> groupedByMonth = {};
    
    for (var reminder in _reminders) {
      // Use completedAt if available, otherwise fall back to updatedAt for old completed reminders
      final completedDateStr = reminder.completedAt ?? reminder.updatedAt;
      if (completedDateStr != null) {
        final completedDate = DateTime.parse(completedDateStr);
        final monthKey = '${completedDate.year}-${completedDate.month.toString().padLeft(2, '0')}';
        
        if (!groupedByMonth.containsKey(monthKey)) {
          groupedByMonth[monthKey] = [];
        }
        groupedByMonth[monthKey]!.add(reminder);
      }
    }

    // Sort months in reverse chronological order
    final sortedMonthKeys = groupedByMonth.keys.toList()
      ..sort((a, b) => b.compareTo(a));

    // Build the list with month headers
    final List<Widget> children = [];
    
    for (var monthKey in sortedMonthKeys) {
      final reminders = groupedByMonth[monthKey]!;
      // Sort reminders within month by completedAt or updatedAt (newest first)
      reminders.sort((a, b) {
        final aDate = a.completedAt ?? a.updatedAt;
        final bDate = b.completedAt ?? b.updatedAt;
        if (aDate == null) return 1;
        if (bDate == null) return -1;
        return bDate.compareTo(aDate);
      });

      // Add month header
      final parts = monthKey.split('-');
      final year = parts[0];
      final month = parts[1];
      children.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
          child: Text(
            '$year年 $month月',
            style: const TextStyle(
              color: Color(0xFF8E8E93),
              fontWeight: FontWeight.w600,
              fontSize: 15,
            ),
          ),
        ),
      );

      // Add reminders for this month
      children.addAll(reminders.map((r) => _buildReminderTile(r, color)));
      children.add(const SizedBox(height: 16));
    }

    children.add(const SizedBox(height: 80));

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      sliver: SliverList(
        delegate: SliverChildListDelegate(children),
      ),
    );
  }

}
