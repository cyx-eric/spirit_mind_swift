import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:intl/intl.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import '../../../db/database_helper.dart';
import '../../../models/reminder.dart';
import '../../../models/reminder_list.dart';
import '../../../services/notification_service.dart';
import '../../../services/badge_service.dart';

class ReminderEditScreen extends StatefulWidget {
  final Reminder? reminder;
  final int? initialListId;
  final bool isFromToday; // New parameter to indicate if opened from 'Today' list

  const ReminderEditScreen({
    Key? key,
    this.reminder,
    this.initialListId,
    this.isFromToday = false,
  }) : super(key: key);

  @override
  State<ReminderEditScreen> createState() => _ReminderEditScreenState();
}

class _ReminderEditScreenState extends State<ReminderEditScreen> with TickerProviderStateMixin {
  final _titleController = TextEditingController();
  final _notesController = TextEditingController();
  final _urlController = TextEditingController();
  
  late AnimationController _saveAnimationController;
  
  bool _hasDate = false;
  DateTime _selectedDate = DateTime.now();
  bool _hasTime = false;
  TimeOfDay _selectedTime = TimeOfDay.now();
  
  int? _selectedListId;
  String? _recurrenceRule;
  int? _notifyBeforeMinutes; // Notification time offset in minutes
  
  // Custom recurrence settings
  String _customFrequency = 'weekly';
  int _customInterval = 1;
  Set<int> _selectedWeekdays = {};
  int _selectedMonthDay = 1;
  String _monthRepeatType = 'date'; // 'date' or 'weekday'
  int _monthWeekOrdinal = 1; // 1-5 (1st, 2nd, 3rd, 4th, last=5)
  int _monthWeekday = 1; // 1-7 (Sun-Sat)
  int _yearMonth = 1; // 1-12
  bool _yearUseWeekday = false; // false=date, true=weekday
  String _endRepeatType = 'never'; // 'never', 'date', 'occurrences'
  DateTime? _endRepeatDate;
  int _endOccurrences = 1;
  
  List<ReminderList> _lists = [];

  @override
  void initState() {
    super.initState();
    _saveAnimationController = AnimationController(
      duration: const Duration(milliseconds: 50),
      vsync: this,
    );
    _loadLists();
    if (widget.reminder != null) {
      final r = widget.reminder!;
      _titleController.text = r.title;
      _notesController.text = r.notes ?? '';
      _selectedListId = r.listId;
      _recurrenceRule = r.recurrenceRule;
      _notifyBeforeMinutes = r.notifyBeforeMinutes;
      
      if (r.dueDate != null) {
        final dt = DateTime.parse(r.dueDate!);
        _hasDate = true;
        _selectedDate = dt;
        _hasTime = dt.hour != 0 || dt.minute != 0;
        _selectedTime = TimeOfDay.fromDateTime(dt);
      }
    } else {
      _selectedListId = widget.initialListId;
      
      // If opened from 'Today' list, auto-fill today's date and current time
      if (widget.isFromToday) {
        _hasDate = true;
        _selectedDate = DateTime.now();
        _hasTime = true;
        _selectedTime = TimeOfDay.now();
      }
    }
  }

  Future<void> _animateSaveButton() async {
    await _saveAnimationController.forward();
    await Future.delayed(const Duration(milliseconds: 20));
    await _saveAnimationController.reverse();
  }

  Future<void> _loadLists() async {
    final lists = await DatabaseHelper.instance.readAllReminderLists();
    setState(() {
      _lists = lists;
      if (_selectedListId == null && _lists.isNotEmpty) {
        _selectedListId = _lists.first.id;
      }
    });
  }

  Future<void> _save() async {
    if (_titleController.text.trim().isEmpty) return;
    if (_selectedListId == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请选择一个列表')));
      return;
    }

    String? dueDateStr;
    if (_hasDate) {
      final d = _selectedDate;
      final t = _hasTime ? _selectedTime : const TimeOfDay(hour: 0, minute: 0);
      final dt = DateTime(d.year, d.month, d.day, t.hour, t.minute);
      dueDateStr = dt.toIso8601String();
    }

    final reminder = Reminder(
      id: widget.reminder?.id,
      listId: _selectedListId!,
      title: _titleController.text.trim(),
      notes: _notesController.text.trim().isEmpty ? null : _notesController.text.trim(),
      isCompleted: widget.reminder?.isCompleted ?? false,
      dueDate: dueDateStr,
      isFlagged: widget.reminder?.isFlagged ?? false,
      priority: widget.reminder?.priority ?? 0,
      recurrenceRule: _recurrenceRule,
      notifyBeforeMinutes: _notifyBeforeMinutes,
      createdAt: widget.reminder?.createdAt ?? DateTime.now().toIso8601String(),
      updatedAt: DateTime.now().toIso8601String(),
    );

    if (widget.reminder == null) {
      final id = await DatabaseHelper.instance.createReminder(reminder);
      // Schedule notification for new reminder
      if (id != null && dueDateStr != null) {
        final newReminder = reminder.copyWith(id: id);
        await NotificationService().scheduleReminderNotification(newReminder);
      }
    } else {
      await DatabaseHelper.instance.updateReminder(reminder);
      // Update notification
      await NotificationService().updateReminderNotification(reminder);
    }

    // Update badge count after saving
    await BadgeService().updateBadge();

    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: Column(
        children: [
          // Custom AppBar integrated with body
          SafeArea(
            bottom: false,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              color: const Color(0xFF000000),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    icon: AnimatedBuilder(
                      animation: _saveAnimationController,
                      builder: (context, child) {
                        return Transform.scale(
                          scale: 1.0 + (0.2 * _saveAnimationController.value),
                          child: Icon(Icons.close, color: Colors.white, size: 28),
                        );
                      },
                    ),
                    onPressed: () async {
                      await _animateSaveButton();
                      Navigator.pop(context);
                    },
                  ),
                  const Text(
                    '新提醒事项',
                    style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                  IconButton(
                    icon: AnimatedBuilder(
                      animation: _saveAnimationController,
                      builder: (context, child) {
                        return Transform.scale(
                          scale: 1.0 + (0.2 * _saveAnimationController.value),
                          child: Icon(Icons.check, color: Colors.white, size: 28),
                        );
                      },
                    ),
                    onPressed: () async {
                      await _animateSaveButton();
                      _save();
                    },
                  ),
                ],
              ),
            ),
          ),
          // Body content
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
              children: [
                _buildTextFields(),
                const SizedBox(height: 20),
                _buildDateTimeSection(),
                const SizedBox(height: 16),
                _buildRecurrenceSection(),
                if (_recurrenceRule != null && _recurrenceRule != 'never') ...[
                  const SizedBox(height: 16),
                  _buildEndRepeatSection(),
                ],
                if (_hasDate) ...[
                  const SizedBox(height: 16),
                  _buildNotificationSection(),
                ],
                const SizedBox(height: 20),
                const Padding(
                  padding: EdgeInsets.only(left: 16, bottom: 8),
                  child: Text(
                    '更多选项',
                    style: TextStyle(color: Color(0xFF8E8E93), fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                _buildListSelector(),
                const SizedBox(height: 16),
                // Delete button - only show when editing existing reminder
                if (widget.reminder != null) ...[
                  const SizedBox(height: 20),
                  _buildDeleteButton(),
                  const SizedBox(height: 40),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTextFields() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        children: [
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(
              hintText: '标题',
              hintStyle: TextStyle(color: Color(0xFF636366)),
              border: InputBorder.none,
            ),
            style: const TextStyle(fontSize: 17, color: Colors.white),
            maxLines: null,
            minLines: 1,
            autofocus: false,
          ),
          const Divider(height: 1, thickness: 0.5, color: Color(0xFF38383A)),
          const SizedBox(height: 8),
          TextField(
            controller: _notesController,
            decoration: const InputDecoration(
              hintText: '备注',
              hintStyle: TextStyle(color: Color(0xFF636366)),
              border: InputBorder.none,
            ),
            maxLines: 3,
            minLines: 1,
            style: const TextStyle(fontSize: 15, color: Color(0xFFAEAEB2)),
          ),
          const Divider(height: 1, thickness: 0.5, color: Color(0xFF38383A)),
          const SizedBox(height: 8),
          TextField(
            controller: _urlController,
            decoration: const InputDecoration(
              hintText: 'URL',
              hintStyle: TextStyle(color: Color(0xFF636366)),
              border: InputBorder.none,
            ),
            maxLines: null,
            minLines: 1,
            style: const TextStyle(fontSize: 15, color: Color(0xFFAEAEB2)),
          ),
        ],
      ),
    );
  }

  Widget _buildDateTimeSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 16, bottom: 8),
          child: Text(
            '日期与时间',
            style: TextStyle(color: Color(0xFF8E8E93), fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF1C1C1E),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              _buildDateToggle(),
              if (_hasDate) ...[
                const Divider(height: 1, thickness: 0.5, color: Color(0xFF38383A)),
                _buildCalendar(),
                const Divider(height: 1, thickness: 0.5, color: Color(0xFF38383A)),
                _buildTimeToggle(),
              ],
            ],
          ),
        ),
      ],
    );
  }
  
  Widget _buildDateToggle() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: Colors.red,
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Icon(Icons.calendar_today, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('日期', style: TextStyle(color: Colors.white, fontSize: 17)),
                if (_hasDate)
                  Text(
                    _formatDateLabel(_selectedDate),
                    style: const TextStyle(color: Color(0xFF0A84FF), fontSize: 15),
                  ),
              ],
            ),
          ),
          CupertinoSwitch(
            value: _hasDate,
            onChanged: (val) => setState(() => _hasDate = val),
            activeColor: const Color(0xFF34C759),
          ),
        ],
      ),
    );
  }
  
  String _formatDateLabel(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final dateOnly = DateTime(date.year, date.month, date.day);
  
    if (dateOnly == today) {
      return '今天';
    } else if (dateOnly == tomorrow) {
      return '明天';
    } else {
      return DateFormat('MM月dd日').format(date);
    }
  }
  
  Widget _buildCalendar() {
    return Container(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          _buildCalendarHeader(),
          const SizedBox(height: 16),
          _buildCalendarGrid(),
        ],
      ),
    );
  }
  
  Widget _buildCalendarHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          '${_selectedDate.year}年${_selectedDate.month}月',
          style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
        ),
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.chevron_left, color: Color(0xFF0A84FF)),
              onPressed: () {
                setState(() {
                  _selectedDate = DateTime(_selectedDate.year, _selectedDate.month - 1, _selectedDate.day);
                });
              },
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right, color: Color(0xFF0A84FF)),
              onPressed: () {
                setState(() {
                  _selectedDate = DateTime(_selectedDate.year, _selectedDate.month + 1, _selectedDate.day);
                });
              },
            ),
          ],
        ),
      ],
    );
  }
  
  Widget _buildCalendarGrid() {
    final firstDayOfMonth = DateTime(_selectedDate.year, _selectedDate.month, 1);
    final lastDayOfMonth = DateTime(_selectedDate.year, _selectedDate.month + 1, 0);
    final daysInMonth = lastDayOfMonth.day;
    // weekday: 1=Monday, 7=Sunday in Dart
    // For grid: Monday=0, Tuesday=1, ..., Sunday=6
    final firstWeekday = firstDayOfMonth.weekday - 1; // Convert 1-7 to 0-6 (Mon-Sun)
  
    final weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
      
    return Column(
      children: [
        // Weekday headers
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: weekdays.map((day) => SizedBox(
            width: 40,
            child: Text(
              day,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 12),
            ),
          )).toList(),
        ),
        const SizedBox(height: 12),
        // Calendar days
        ...List.generate(6, (weekIndex) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: List.generate(7, (dayIndex) {
                final dayNumber = weekIndex * 7 + dayIndex - firstWeekday + 1;
                if (dayNumber < 1 || dayNumber > daysInMonth) {
                  return const SizedBox(width: 40, height: 40);
                }
                  
                final isSelected = dayNumber == _selectedDate.day;
                final isToday = DateTime.now().day == dayNumber &&
                    DateTime.now().month == _selectedDate.month &&
                    DateTime.now().year == _selectedDate.year;
                  
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _selectedDate = DateTime(_selectedDate.year, _selectedDate.month, dayNumber);
                    });
                  },
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: isSelected ? const Color(0xFF0A84FF) : Colors.transparent,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$dayNumber',
                      style: TextStyle(
                        color: isSelected ? Colors.white : (isToday ? const Color(0xFF0A84FF) : Colors.white),
                        fontSize: 17,
                        fontWeight: isSelected || isToday ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                  ),
                );
              }),
            ),
          );
        }),
      ],
    );
  }
  
  Widget _buildTimeToggle() {
    return Material(
      color: Colors.transparent,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Colors.blue,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Icon(Icons.access_time, color: Colors.white, size: 18),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('时间', style: TextStyle(color: Colors.white, fontSize: 17)),
                      if (_hasTime)
                        Text(
                          '${_selectedTime.hour.toString().padLeft(2, '0')}:${_selectedTime.minute.toString().padLeft(2, '0')}',
                          style: const TextStyle(color: Color(0xFF0A84FF), fontSize: 15),
                        ),
                    ],
                  ),
                ),
                CupertinoSwitch(
                  value: _hasTime,
                  onChanged: (val) => setState(() => _hasTime = val),
                  activeColor: const Color(0xFF34C759),
                ),
              ],
            ),
          ),
          if (_hasTime) ...[
            const Divider(height: 1, thickness: 0.5, color: Color(0xFF38383A)),
            _buildTimePicker(),
          ],
        ],
      ),
    );
  }

  Widget _buildTimePicker() {
    return Container(
      height: 200,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Hours picker
          SizedBox(
            width: 80,
            child: CupertinoPicker(
              scrollController: FixedExtentScrollController(initialItem: _selectedTime.hour),
              itemExtent: 40,
              onSelectedItemChanged: (index) {
                setState(() {
                  _selectedTime = TimeOfDay(hour: index, minute: _selectedTime.minute);
                });
              },
              children: List.generate(24, (index) {
                return Center(
                  child: Text(
                    index.toString().padLeft(2, '0'),
                    style: const TextStyle(color: Colors.white, fontSize: 24),
                  ),
                );
              }),
            ),
          ),
          const Text(':', style: TextStyle(color: Colors.white, fontSize: 24)),
          // Minutes picker
          SizedBox(
            width: 80,
            child: CupertinoPicker(
              scrollController: FixedExtentScrollController(initialItem: _selectedTime.minute),
              itemExtent: 40,
              onSelectedItemChanged: (index) {
                setState(() {
                  _selectedTime = TimeOfDay(hour: _selectedTime.hour, minute: index);
                });
              },
              children: List.generate(60, (index) {
                return Center(
                  child: Text(
                    index.toString().padLeft(2, '0'),
                    style: const TextStyle(color: Colors.white, fontSize: 24),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }
  
  Widget _buildRecurrenceSection() {
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(12),
        ),
        child: InkWell(
          onTap: _showRecurrencePicker,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Colors.grey,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Icon(Icons.repeat, color: Colors.white, size: 18),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text('重复', style: TextStyle(color: Colors.white, fontSize: 17)),
                ),
                Text(
                  _getRecurrenceDisplayText(),
                  style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 17),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.arrow_drop_down, color: Color(0xFF8E8E93), size: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
  
  Widget _buildEndRepeatSection() {
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(12),
        ),
        child: InkWell(
          onTap: () => _showEndRepeatPicker(context, setState),
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Colors.orange,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Icon(Icons.event_busy, color: Colors.white, size: 18),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text('结束重复', style: TextStyle(color: Colors.white, fontSize: 17)),
                ),
                Text(
                  _getEndRepeatLabel(),
                  style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 17),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right, color: Color(0xFF8E8E93), size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
  
  static const _recurrenceMap = {
    'hourly': '每小时',
    'daily': '每天',
    'weekdays': '工作日',
    'weekends': '周末',
    'weekly': '每周',
    'biweekly': '每两周',
    'monthly': '每月',
    'quarterly': '每3个月',
    'semiannual': '每6个月',
    'yearly': '每年',
    'custom': '自定义',
  };
  
  String _getRecurrenceDisplayText() {
    if (_recurrenceRule == null) {
      return '永不';
    }
    
    if (_recurrenceRule == 'custom') {
      // Generate custom recurrence display text
      return _generateCustomRecurrenceText();
    }
    
    return _recurrenceMap[_recurrenceRule] ?? _recurrenceRule!;
  }
  
  String _generateCustomRecurrenceText() {
    String result = '';
    
    // Build prefix
    if (_customInterval > 1) {
      switch (_customFrequency) {
        case 'hourly':
          result = '每$_customInterval个小时';
          break;
        case 'daily':
          result = '每$_customInterval天';
          break;
        case 'weekly':
          result = '每$_customInterval周';
          break;
        case 'monthly':
          result = '每$_customInterval个月';
          break;
        case 'yearly':
          result = '每$_customInterval年';
          break;
      }
    } else {
      switch (_customFrequency) {
        case 'hourly':
          result = '每小时';
          break;
        case 'daily':
          result = '每天';
          break;
        case 'weekly':
          result = '每周';
          break;
        case 'monthly':
          result = '每月';
          break;
        case 'yearly':
          result = '每年';
          break;
      }
    }
    
    // Add specific details
    if (_customFrequency == 'weekly' && _selectedWeekdays.isNotEmpty) {
      List<String> weekdayNames = [];
      List<int> sortedWeekdays = _selectedWeekdays.toList()..sort();
      for (int day in sortedWeekdays) {
        weekdayNames.add(_getWeekdayShortText(day));
      }
      result += '在${weekdayNames.join('、')}';
    } else if (_customFrequency == 'monthly') {
      if (_monthRepeatType == 'weekday') {
        String ordinal = _getOrdinalText(_monthWeekOrdinal);
        String weekday = _getWeekdayText(_monthWeekday);
        result += '的$ordinal$weekday';
      } else {
        result += '的第$_selectedMonthDay天';
      }
    } else if (_customFrequency == 'yearly') {
      if (_yearUseWeekday) {
        String ordinal = _getOrdinalText(_monthWeekOrdinal);
        String weekday = _getWeekdayText(_monthWeekday);
        result += '的$ordinal$weekday$_yearMonth月';
      } else {
        result += '$_yearMonth月';
      }
    }
    
    return result;
  }
  
  String _getWeekdayShortText(int weekday) {
    switch (weekday) {
      case 1: return '周日';
      case 2: return '周一';
      case 3: return '周二';
      case 4: return '周三';
      case 5: return '周四';
      case 6: return '周五';
      case 7: return '周六';
      default: return '周日';
    }
  }
  
  void _showRecurrencePicker() {
    showCupertinoModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        height: 350,
        decoration: const BoxDecoration(
          color: Color(0xFF1C1C1E),
          borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消', style: TextStyle(color: Color(0xFF0A84FF), fontSize: 17)),
                  ),
                  const Text('重复', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('完成', style: TextStyle(color: Color(0xFF0A84FF), fontSize: 17, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, thickness: 0.5, color: Color(0xFF38383A)),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  _buildRecurrenceOption('永不', null),
                  _buildRecurrenceOption('每小时', 'hourly'),
                  _buildRecurrenceOption('每天', 'daily'),
                  _buildRecurrenceOption('工作日', 'weekdays'),
                  _buildRecurrenceOption('周末', 'weekends'),
                  _buildRecurrenceOption('每周', 'weekly'),
                  _buildRecurrenceOption('每两周', 'biweekly'),
                  _buildRecurrenceOption('每月', 'monthly'),
                  _buildRecurrenceOption('每3个月', 'quarterly'),
                  _buildRecurrenceOption('每6个月', 'semiannual'),
                  _buildRecurrenceOption('每年', 'yearly'),
                  _buildRecurrenceOption('自定义', 'custom'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
  
  Widget _buildRecurrenceOption(String label, String? value) {
    final isSelected = _recurrenceRule == value;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          Navigator.pop(context);
          if (value == 'custom') {
            // Navigate to custom recurrence detail page
            _showCustomRecurrenceScreen();
          } else {
            setState(() => _recurrenceRule = value);
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Color(0xFF38383A), width: 0.5)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: const TextStyle(color: Colors.white, fontSize: 17)),
              if (isSelected)
                const Icon(Icons.check, color: Color(0xFF0A84FF), size: 24),
            ],
          ),
        ),
      ),
    );
  }

  void _showCustomRecurrenceScreen() {
    showCupertinoModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      expand: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => Container(
          height: MediaQuery.of(context).size.height * 0.9,
          decoration: const BoxDecoration(
            color: Color(0xFF000000),
            borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
          ),
          child: Column(
            children: [
              // Header
              SafeArea(
                bottom: false,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('取消', style: TextStyle(color: Color(0xFF0A84FF), fontSize: 17)),
                      ),
                      const Text(
                        '自定义',
                        style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
                      ),
                      TextButton(
                        onPressed: () {
                          setState(() => _recurrenceRule = 'custom');
                          Navigator.pop(context);
                        },
                        child: const Text('完成', style: TextStyle(color: Color(0xFF0A84FF), fontSize: 17, fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                ),
              ),
              // Body
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    // Frequency section
                    const Padding(
                      padding: EdgeInsets.only(left: 16, bottom: 8),
                      child: Text('频率', style: TextStyle(color: Color(0xFF8E8E93), fontSize: 13, fontWeight: FontWeight.w600)),
                    ),
                    Material(
                      color: Colors.transparent,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF1C1C1E),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            InkWell(
                              onTap: () => _showFrequencyPicker(context, setModalState),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('频率', style: TextStyle(color: Colors.white, fontSize: 17)),
                                    Row(
                                      children: [
                                        Text(_getFrequencyLabel(_customFrequency), style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 17)),
                                        const SizedBox(width: 4),
                                        const Icon(Icons.arrow_drop_down, color: Color(0xFF8E8E93), size: 24),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const Divider(height: 1, thickness: 0.5, color: Color(0xFF38383A)),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              child: Row(
                                children: [
                                  const Text('每', style: TextStyle(color: Colors.white, fontSize: 17)),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: GestureDetector(
                                      onTap: () => _showIntervalPicker(context, setModalState),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF2C2C2E),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          _customInterval.toString(),
                                          style: const TextStyle(color: Colors.white, fontSize: 17),
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(_getFrequencyUnit(_customFrequency), style: const TextStyle(color: Colors.white, fontSize: 17)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.only(left: 16, bottom: 8, top: 8),
                      child: Text(
                        _getRepeatDescription(),
                        style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 13),
                      ),
                    ),
                    const SizedBox(height: 16),
                    // Conditional sections based on frequency
                    if (_customFrequency == 'weekly') ...[
                      const Padding(
                        padding: EdgeInsets.only(left: 16, bottom: 8),
                        child: Text('星期', style: TextStyle(color: Color(0xFF8E8E93), fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                      Material(
                        color: Colors.transparent,
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFF1C1C1E),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            children: [
                              _buildWeekdayOption('星期日', 1, setModalState),
                              _buildWeekdayOption('星期一', 2, setModalState),
                              _buildWeekdayOption('星期二', 3, setModalState),
                              _buildWeekdayOption('星期三', 4, setModalState),
                              _buildWeekdayOption('星期四', 5, setModalState),
                              _buildWeekdayOption('星期五', 6, setModalState),
                              _buildWeekdayOption('星期六', 7, setModalState),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (_customFrequency == 'monthly') ...[  
                      const Padding(
                        padding: EdgeInsets.only(left: 16, bottom: 8),
                        child: Text('日期', style: TextStyle(color: Color(0xFF8E8E93), fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                      Material(
                        color: Colors.transparent,
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFF1C1C1E),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            children: [
                              InkWell(
                                onTap: () {
                                  setModalState(() => _monthRepeatType = 'date');
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Text('每月日期', style: TextStyle(color: Colors.white, fontSize: 17)),
                                      if (_monthRepeatType == 'date')
                                        const Icon(Icons.check, color: Color(0xFF0A84FF), size: 24),
                                    ],
                                  ),
                                ),
                              ),
                              const Divider(height: 1, thickness: 0.5, color: Color(0xFF38383A)),
                              InkWell(
                                onTap: () {
                                  setModalState(() => _monthRepeatType = 'weekday');
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Text('在...', style: TextStyle(color: Colors.white, fontSize: 17)),
                                      if (_monthRepeatType == 'weekday')
                                        const Icon(Icons.check, color: Color(0xFF0A84FF), size: 24),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_monthRepeatType == 'date') ...[
                        const SizedBox(height: 16),
                        Container(
                          height: 200,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: CupertinoPicker(
                            scrollController: FixedExtentScrollController(initialItem: _selectedMonthDay - 1),
                            itemExtent: 40,
                            onSelectedItemChanged: (index) {
                              setModalState(() => _selectedMonthDay = index + 1);
                            },
                            children: List.generate(31, (index) {
                              return Center(
                                child: Text(
                                  '第${index + 1}天',
                                  style: const TextStyle(color: Colors.white, fontSize: 20),
                                ),
                              );
                            }),
                          ),
                        ),
                      ],
                      if (_monthRepeatType == 'weekday') ...[
                        const SizedBox(height: 16),
                        Container(
                          height: 200,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              // Ordinal picker (第几个)
                              SizedBox(
                                width: 120,
                                child: CupertinoPicker(
                                  scrollController: FixedExtentScrollController(initialItem: _monthWeekOrdinal - 1),
                                  itemExtent: 40,
                                  onSelectedItemChanged: (index) {
                                    setModalState(() => _monthWeekOrdinal = index + 1);
                                  },
                                  children: [
                                    const Center(child: Text('第一个', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('第二个', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('第三个', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('第四个', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('最后一个', style: TextStyle(color: Colors.white, fontSize: 20))),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 20),
                              // Weekday picker (星期几)
                              SizedBox(
                                width: 120,
                                child: CupertinoPicker(
                                  scrollController: FixedExtentScrollController(initialItem: _monthWeekday - 1),
                                  itemExtent: 40,
                                  onSelectedItemChanged: (index) {
                                    setModalState(() => _monthWeekday = index + 1);
                                  },
                                  children: [
                                    const Center(child: Text('星期日', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('星期一', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('星期二', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('星期三', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('星期四', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('星期五', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('星期六', style: TextStyle(color: Colors.white, fontSize: 20))),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                    if (_customFrequency == 'yearly') ...[
                      const Padding(
                        padding: EdgeInsets.only(left: 16, bottom: 8),
                        child: Text('月份', style: TextStyle(color: Color(0xFF8E8E93), fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                      // Month grid selector
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1C1C1E),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 4,
                            childAspectRatio: 2.2,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 8,
                          ),
                          itemCount: 12,
                          itemBuilder: (context, index) {
                            final month = index + 1;
                            final isSelected = _yearMonth == month;
                            return Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () {
                                  setModalState(() => _yearMonth = month);
                                },
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: isSelected ? const Color(0xFF0A84FF) : const Color(0xFF2C2C2E),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    '$month月',
                                    style: TextStyle(
                                      color: isSelected ? Colors.white : const Color(0xFF8E8E93),
                                      fontSize: 15,
                                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 16),
                      // Weekday toggle
                      Material(
                        color: Colors.transparent,
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFF1C1C1E),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('星期', style: TextStyle(color: Colors.white, fontSize: 17)),
                              CupertinoSwitch(
                                value: _yearUseWeekday,
                                onChanged: (value) {
                                  setModalState(() => _yearUseWeekday = value);
                                },
                                activeColor: const Color(0xFF34C759),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_yearUseWeekday) ...[
                        const SizedBox(height: 16),
                        Container(
                          height: 200,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              // Ordinal picker
                              SizedBox(
                                width: 120,
                                child: CupertinoPicker(
                                  scrollController: FixedExtentScrollController(initialItem: _monthWeekOrdinal - 1),
                                  itemExtent: 40,
                                  onSelectedItemChanged: (index) {
                                    setModalState(() => _monthWeekOrdinal = index + 1);
                                  },
                                  children: [
                                    const Center(child: Text('第一个', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('第二个', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('第三个', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('第四个', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('最后一个', style: TextStyle(color: Colors.white, fontSize: 20))),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 20),
                              // Weekday picker
                              SizedBox(
                                width: 120,
                                child: CupertinoPicker(
                                  scrollController: FixedExtentScrollController(initialItem: _monthWeekday - 1),
                                  itemExtent: 40,
                                  onSelectedItemChanged: (index) {
                                    setModalState(() => _monthWeekday = index + 1);
                                  },
                                  children: [
                                    const Center(child: Text('星期日', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('星期一', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('星期二', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('星期三', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('星期四', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('星期五', style: TextStyle(color: Colors.white, fontSize: 20))),
                                    const Center(child: Text('星期六', style: TextStyle(color: Colors.white, fontSize: 20))),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showFrequencyPicker(BuildContext context, StateSetter setModalState) {
    showCupertinoModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        height: 250,
        decoration: const BoxDecoration(
          color: Color(0xFF1C1C1E),
          borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              child: const Text('选择频率', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
            ),
            Expanded(
              child: CupertinoPicker(
                scrollController: FixedExtentScrollController(
                  initialItem: ['hourly', 'daily', 'weekly', 'monthly', 'yearly'].indexOf(_customFrequency),
                ),
                itemExtent: 40,
                onSelectedItemChanged: (index) {
                  final frequencies = ['hourly', 'daily', 'weekly', 'monthly', 'yearly'];
                  setModalState(() {
                    _customFrequency = frequencies[index];
                    _selectedWeekdays.clear();
                  });
                },
                children: [
                  const Center(child: Text('小时', style: TextStyle(color: Colors.white, fontSize: 20))),
                  const Center(child: Text('天', style: TextStyle(color: Colors.white, fontSize: 20))),
                  const Center(child: Text('周', style: TextStyle(color: Colors.white, fontSize: 20))),
                  const Center(child: Text('月', style: TextStyle(color: Colors.white, fontSize: 20))),
                  const Center(child: Text('年', style: TextStyle(color: Colors.white, fontSize: 20))),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('完成', style: TextStyle(color: Color(0xFF0A84FF), fontSize: 17, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showIntervalPicker(BuildContext context, StateSetter setModalState) {
    showCupertinoModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        height: 250,
        decoration: const BoxDecoration(
          color: Color(0xFF1C1C1E),
          borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              child: const Text('选择间隔', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
            ),
            Expanded(
              child: CupertinoPicker(
                scrollController: FixedExtentScrollController(initialItem: _customInterval - 1),
                itemExtent: 40,
                onSelectedItemChanged: (index) {
                  setModalState(() => _customInterval = index + 1);
                },
                children: List.generate(30, (index) {
                  return Center(
                    child: Text(
                      (index + 1).toString(),
                      style: const TextStyle(color: Colors.white, fontSize: 20),
                    ),
                  );
                }),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('完成', style: TextStyle(color: Color(0xFF0A84FF), fontSize: 17, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _getFrequencyLabel(String frequency) {
    switch (frequency) {
      case 'hourly': return '小时';
      case 'daily': return '天';
      case 'weekly': return '周';
      case 'monthly': return '月';
      case 'yearly': return '年';
      default: return '周';
    }
  }

  String _getFrequencyUnit(String frequency) {
    switch (frequency) {
      case 'hourly': return '个小时';
      case 'daily': return '天';
      case 'weekly': return '周';
      case 'monthly': return '个月';
      case 'yearly': return '年';
      default: return '周';
    }
  }

  String _getRepeatDescription() {
    String interval = _customInterval > 1 ? '$_customInterval' : '';
    
    switch (_customFrequency) {
      case 'hourly':
        return '日程将每${interval}个小时重复一次。';
      case 'daily':
        return '日程将每$interval天重复一次。';
      case 'weekly':
        if (_selectedWeekdays.isNotEmpty) {
          return '日程将每$interval周在选定的星期几重复。';
        }
        return '日程将每$interval周重复一次。';
      case 'monthly':
        if (_monthRepeatType == 'weekday') {
          String ordinal = _getOrdinalText(_monthWeekOrdinal);
          String weekday = _getWeekdayText(_monthWeekday);
          return '日程将每$interval月于$ordinal$weekday重复。';
        }
        return '日程将每$interval月于第$_selectedMonthDay天重复。';
      case 'yearly':
        String month = '$_yearMonth月';
        if (_yearUseWeekday) {
          String ordinal = _getOrdinalText(_monthWeekOrdinal);
          String weekday = _getWeekdayText(_monthWeekday);
          return '日程将每年$month于$ordinal$weekday重复。';
        }
        return '日程将每年$month重复。';
      default:
        return '日程将每周重复一次。';
    }
  }

  String _getOrdinalText(int ordinal) {
    switch (ordinal) {
      case 1: return '第1个';
      case 2: return '第2个';
      case 3: return '第3个';
      case 4: return '第4个';
      case 5: return '最后一个';
      default: return '第1个';
    }
  }

  String _getWeekdayText(int weekday) {
    switch (weekday) {
      case 1: return '星期日';
      case 2: return '星期一';
      case 3: return '星期二';
      case 4: return '星期三';
      case 5: return '星期四';
      case 6: return '星期五';
      case 7: return '星期六';
      default: return '星期日';
    }
  }

  Widget _buildWeekdayOption(String label, int weekday, StateSetter setModalState) {
    final isSelected = _selectedWeekdays.contains(weekday);
    return InkWell(
      onTap: () {
        setModalState(() {
          if (isSelected) {
            _selectedWeekdays.remove(weekday);
          } else {
            _selectedWeekdays.add(weekday);
          }
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0xFF38383A), width: 0.5)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(color: Colors.white, fontSize: 17)),
            if (isSelected)
              const Icon(Icons.check, color: Color(0xFF0A84FF), size: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildListSelector() {
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(12),
        ),
        child: InkWell(
          onTap: _showListPicker,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A84FF),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Icon(Icons.list, color: Colors.white, size: 18),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text('列表', style: TextStyle(color: Colors.white, fontSize: 17)),
                ),
                Text(
                  _selectedListId != null && _lists.isNotEmpty
                      ? _lists.firstWhere((l) => l.id == _selectedListId).name
                      : '提醒',
                  style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 17),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right, color: Color(0xFF8E8E93), size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showListPicker() {
    showCupertinoModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        height: min(400, MediaQuery.of(context).size.height * 0.5),
        decoration: const BoxDecoration(
          color: Color(0xFF1C1C1E),
          borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('', style: TextStyle(color: Colors.transparent)),
                  const Text('列表', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('完成', style: TextStyle(color: Color(0xFF0A84FF), fontSize: 17)),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, thickness: 0.5, color: Color(0xFF38383A)),
            Expanded(
              child: ListView.builder(
                itemCount: _lists.length,
                itemBuilder: (ctx, i) {
                  final list = _lists[i];
                  final isSelected = _selectedListId == list.id;
                  return Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () {
                        setState(() => _selectedListId = list.id);
                        Navigator.pop(context);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        decoration: const BoxDecoration(
                          border: Border(bottom: BorderSide(color: Color(0xFF38383A), width: 0.5)),
                        ),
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
                              child: Text(list.name, style: const TextStyle(color: Colors.white, fontSize: 17)),
                            ),
                            if (isSelected)
                              const Icon(Icons.check, color: Color(0xFF0A84FF), size: 24),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDeleteButton() {
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(12),
        ),
        child: InkWell(
          onTap: _deleteReminder,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text(
                  '删除提醒',
                  style: TextStyle(
                    color: Color(0xFFFF3B30),
                    fontSize: 17,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _deleteReminder() async {
    // Use CupertinoAlertDialog for delete confirmation
    final confirm = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('删除提醒'),
        content: const Text('确定要删除这条提醒吗？'),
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

    if (confirm == true && widget.reminder?.id != null) {
      // Cancel notification
      await NotificationService().cancelNotification(widget.reminder!.id!);
      // Delete from database
      await DatabaseHelper.instance.deleteReminder(widget.reminder!.id!);
      // Close the screen
      if (mounted) {
        Navigator.pop(context);
      }
    }
  }

  void _showYearMonthDayPicker(BuildContext context, StateSetter setModalState) {
    // This method is no longer needed with the new year repeat UI
    // Kept for backward compatibility
  }

  int _getDaysInMonth(int month) {
    switch (month) {
      case 2: return 29; // Consider leap year
      case 4:
      case 6:
      case 9:
      case 11:
        return 30;
      default:
        return 31;
    }
  }

  void _showEndRepeatPicker(BuildContext context, StateSetter setModalState) {
    showCupertinoModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        height: MediaQuery.of(context).size.height * 0.6,
        decoration: const BoxDecoration(
          color: Color(0xFF000000),
          borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
        ),
        child: Column(
          children: [
            SafeArea(
              bottom: false,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('取消', style: TextStyle(color: Color(0xFF0A84FF), fontSize: 17)),
                    ),
                    const Text(
                      '结束重复',
                      style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
                    ),
                    TextButton(
                      onPressed: () {
                        // Update main state when closing
                        setState(() {});
                        Navigator.pop(context);
                      },
                      child: const Text('完成', style: TextStyle(color: Color(0xFF0A84FF), fontSize: 17, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Material(
                    color: Colors.transparent,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF1C1C1E),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          InkWell(
                            onTap: () {
                              setModalState(() => _endRepeatType = 'never');
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('永不', style: TextStyle(color: Colors.white, fontSize: 17)),
                                  if (_endRepeatType == 'never')
                                    const Icon(Icons.check, color: Color(0xFF0A84FF), size: 24),
                                ],
                              ),
                            ),
                          ),
                          const Divider(height: 1, thickness: 0.5, color: Color(0xFF38383A)),
                          InkWell(
                            onTap: () {
                              setModalState(() => _endRepeatType = 'date');
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('在某日期', style: TextStyle(color: Colors.white, fontSize: 17)),
                                  if (_endRepeatType == 'date')
                                    const Icon(Icons.check, color: Color(0xFF0A84FF), size: 24),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_endRepeatType == 'date') ...[
                    const SizedBox(height: 16),
                    Material(
                      color: Colors.transparent,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF1C1C1E),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: SizedBox(
                          height: 200,
                          child: CupertinoDatePicker(
                            mode: CupertinoDatePickerMode.date,
                            initialDateTime: _endRepeatDate ?? DateTime.now().add(const Duration(days: 30)),
                            minimumDate: DateTime.now(),
                            backgroundColor: const Color(0xFF1C1C1E),
                            onDateTimeChanged: (date) {
                              setModalState(() => _endRepeatDate = date);
                              // Also update main state
                              setState(() => _endRepeatDate = date);
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _getEndRepeatLabel() {
    switch (_endRepeatType) {
      case 'never':
        return '永不';
      case 'date':
        if (_endRepeatDate != null) {
          return '${_endRepeatDate!.year}年${_endRepeatDate!.month}月${_endRepeatDate!.day}日';
        }
        return '在某日期';
      case 'occurrences':
        return '$_endOccurrences次后';
      default:
        return '永不';
    }
  }

  Widget _buildNotificationSection() {
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(12),
        ),
        child: InkWell(
          onTap: _showNotificationPicker,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Colors.purple,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Icon(Icons.notifications, color: Colors.white, size: 18),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text('提前提醒', style: TextStyle(color: Colors.white, fontSize: 17)),
                ),
                Text(
                  _getNotificationLabel(),
                  style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 17),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right, color: Color(0xFF8E8E93), size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _getNotificationLabel() {
    if (_notifyBeforeMinutes == null || _notifyBeforeMinutes == 0) {
      return '无';
    }
    
    if (_notifyBeforeMinutes! < 60) {
      return '提前${_notifyBeforeMinutes}分钟';
    } else if (_notifyBeforeMinutes! < 1440) {
      final hours = _notifyBeforeMinutes! ~/ 60;
      return '提前${hours}小时';
    } else {
      final days = _notifyBeforeMinutes! ~/ 1440;
      return '提前${days}天';
    }
  }

  void _showNotificationPicker() {
    showCupertinoModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        height: 400,
        decoration: const BoxDecoration(
          color: Color(0xFF1C1C1E),
          borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消', style: TextStyle(color: Color(0xFF0A84FF), fontSize: 17)),
                  ),
                  const Text('提前提醒', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('完成', style: TextStyle(color: Color(0xFF0A84FF), fontSize: 17, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, thickness: 0.5, color: Color(0xFF38383A)),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  _buildNotificationOption('无', null),
                  _buildNotificationOption('提前5分钟', 5),
                  _buildNotificationOption('提前10分钟', 10),
                  _buildNotificationOption('提前15分钟', 15),
                  _buildNotificationOption('提前30分钟', 30),
                  _buildNotificationOption('提前1小时', 60),
                  _buildNotificationOption('提前2小时', 120),
                  _buildNotificationOption('提前1天', 1440),
                  _buildNotificationOption('提前2天', 2880),
                  _buildNotificationOption('提前1周', 10080),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotificationOption(String label, int? minutes) {
    final isSelected = _notifyBeforeMinutes == minutes;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          setState(() => _notifyBeforeMinutes = minutes);
          Navigator.pop(context);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Color(0xFF38383A), width: 0.5)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: const TextStyle(color: Colors.white, fontSize: 17)),
              if (isSelected)
                const Icon(Icons.check, color: Color(0xFF0A84FF), size: 24),
            ],
          ),
        ),
      ),
    );
  }
}
