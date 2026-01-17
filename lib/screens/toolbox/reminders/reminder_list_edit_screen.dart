import 'package:flutter/material.dart';
import '../../../db/database_helper.dart';
import '../../../models/reminder_list.dart';

class ReminderListEditScreen extends StatefulWidget {
  final ReminderList? reminderList;

  const ReminderListEditScreen({Key? key, this.reminderList}) : super(key: key);

  @override
  State<ReminderListEditScreen> createState() => _ReminderListEditScreenState();
}

class _ReminderListEditScreenState extends State<ReminderListEditScreen> {
  final _nameController = TextEditingController();
  late int _selectedColor;
  late int _selectedIcon;

  @override
  void initState() {
    super.initState();
    if (widget.reminderList != null) {
      _nameController.text = widget.reminderList!.name;
      _selectedColor = widget.reminderList!.color;
      _selectedIcon = widget.reminderList!.icon;
    } else {
      _selectedColor = Colors.blue.value;
      _selectedIcon = Icons.list.codePoint;
    }
  }

  Future<void> _save() async {
    if (_nameController.text.trim().isEmpty) return;

    final list = ReminderList(
      id: widget.reminderList?.id,
      name: _nameController.text.trim(),
      color: _selectedColor,
      icon: _selectedIcon,
      createdAt: widget.reminderList?.createdAt ?? DateTime.now().toIso8601String(),
      sortOrder: widget.reminderList?.sortOrder ?? 0,
    );

    if (widget.reminderList == null) {
      await DatabaseHelper.instance.createReminderList(list);
    } else {
      await DatabaseHelper.instance.updateReminderList(list);
    }

    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1C1C1E),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          '新建列表',
          style: TextStyle(color: Colors.white),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.check, color: Colors.blue, size: 28),
            onPressed: _save,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            // Preview section with icon and name
            Container(
              padding: const EdgeInsets.symmetric(vertical: 32),
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C1E),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: Color(_selectedColor),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      IconData(_selectedIcon, fontFamily: 'MaterialIcons'),
                      size: 45,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 32),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2C2C2E),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: TextField(
                      controller: _nameController,
                      textAlign: TextAlign.center,
                      decoration: const InputDecoration(
                        hintText: '列表名称',
                        hintStyle: TextStyle(color: Color(0xFF636366)),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(vertical: 4),
                      ),
                      style: const TextStyle(
                        fontSize: 18,
                        color: Colors.white,
                        fontWeight: FontWeight.w500,
                      ),
                      autofocus: widget.reminderList == null,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            // List type selector
            Container(
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C1E),
                borderRadius: BorderRadius.circular(12),
              ),
              child: InkWell(
                onTap: () {},
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Icon(Icons.list, color: Color(0xFF0A84FF), size: 24),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '列表类型',
                          style: TextStyle(color: Colors.white, fontSize: 17),
                        ),
                      ),
                      Text(
                        '标准',
                        style: TextStyle(color: Color(0xFF8E8E93), fontSize: 17),
                      ),
                      SizedBox(width: 4),
                      Icon(Icons.chevron_right, color: Color(0xFF8E8E93), size: 20),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            _buildColorPicker(),
            const SizedBox(height: 24),
            _buildIconPicker(),
          ],
        ),
      ),
    );
  }

  Widget _buildColorPicker() {
    final colors = [
      const Color(0xFFFF3B30), // Red
      const Color(0xFFFF9500), // Orange
      const Color(0xFFFFCC00), // Yellow
      const Color(0xFF34C759), // Green
      const Color(0xFF00C7BE), // Teal/Cyan
      const Color(0xFF007AFF), // Blue (default iOS blue)
      const Color(0xFF5856D6), // Purple
      const Color(0xFFFF2D55), // Pink
      const Color(0xFFA2845E), // Brown
      const Color(0xFF8E8E93), // Gray
      const Color(0xFFAF52DE), // Light Purple
      const Color(0xFFFFC0CB), // Light Pink
    ];

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(16),
      child: Wrap(
        spacing: 16,
        runSpacing: 16,
        alignment: WrapAlignment.center,
        children: colors.map((c) {
          final isSelected = c.value == _selectedColor;
          return GestureDetector(
            onTap: () => setState(() => _selectedColor = c.value),
            child: Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: c,
                shape: BoxShape.circle,
                border: isSelected 
                  ? Border.all(color: Colors.white.withOpacity(0.5), width: 3)
                  : null,
                boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: c.withOpacity(0.5),
                        blurRadius: 8,
                        spreadRadius: 2,
                      ),
                    ]
                  : null,
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildIconPicker() {
    final icons = [
      Icons.sentiment_satisfied_alt, // Emoji
      Icons.list,
      Icons.bookmark,
      Icons.flag,
      Icons.card_giftcard, // Gift
      Icons.cake,
      Icons.school,
      Icons.backpack,
      Icons.straighten, // Ruler
      Icons.note,
      Icons.menu_book,
      Icons.credit_card,
      Icons.wallet,
      Icons.camera,
      Icons.fitness_center,
      Icons.directions_run,
      Icons.restaurant,
      Icons.local_bar, // Wine glass
      Icons.medical_services,
      Icons.home,
      Icons.apartment,
      Icons.account_balance, // Building
      Icons.forest, // Nature
      Icons.desktop_mac,
      Icons.music_note,
      Icons.computer,
      Icons.sports_esports, // Gamepad
      Icons.headset,
      Icons.brush, // Leaf
      Icons.eco,
      Icons.person,
      Icons.people,
      Icons.family_restroom,
    ];

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(16),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        alignment: WrapAlignment.center,
        children: icons.map((icon) {
          final isSelected = icon.codePoint == _selectedIcon;
          return GestureDetector(
            onTap: () => setState(() => _selectedIcon = icon.codePoint),
            child: Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: isSelected 
                  ? const Color(0xFF2C2C2E)
                  : const Color(0xFF1C1C1E),
                shape: BoxShape.circle,
                border: isSelected 
                  ? Border.all(color: const Color(0xFF0A84FF), width: 2)
                  : Border.all(color: const Color(0xFF38383A), width: 1),
              ),
              child: Icon(
                icon,
                color: isSelected ? Colors.white : const Color(0xFF8E8E93),
                size: 24,
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
