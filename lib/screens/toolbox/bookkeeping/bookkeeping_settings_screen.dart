import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';
import 'package:share_plus/share_plus.dart';

import '../../../db/database_helper.dart';
import '../../../models/bookkeeping/bk_account.dart';
import '../../../models/bookkeeping/bk_category.dart';
import 'widgets/bk_ui.dart';

class BookkeepingSettingsScreen extends StatefulWidget {
  const BookkeepingSettingsScreen({super.key});

  @override
  State<BookkeepingSettingsScreen> createState() => _BookkeepingSettingsScreenState();
}

class _BookkeepingSettingsScreenState extends State<BookkeepingSettingsScreen> {
  bool _loading = true;
  int _tab = 0;
  String _catType = 'expense';
  List<BkCategory> _cats = const [];
  List<BkAccount> _accounts = const [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final cats = await DatabaseHelper.instance.readBkCategories(type: _catType, includeInactive: true);
    final accs = await DatabaseHelper.instance.readBkAccounts(includeInactive: true);
    if (!mounted) return;
    setState(() {
      _cats = cats;
      _accounts = accs;
      _loading = false;
    });
  }

  void _openMenu() {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'settings-actions',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        return Stack(
          children: [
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
              child: _buildActionsMenu(dialogContext),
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

  Widget _buildActionsMenu(BuildContext dialogContext) {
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
                icon: Icons.add,
                label: '新增',
                onTap: () {
                  Navigator.of(dialogContext).pop();
                  _addItem();
                },
              ),
              const Divider(height: 1, color: Colors.white10, indent: 16, endIndent: 16),
              _buildActionRow(
                icon: Icons.file_download,
                label: '导出本月流水 CSV',
                onTap: () {
                  Navigator.of(dialogContext).pop();
                  _exportCsv();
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

  Future<void> _addItem() async {
    if (_tab == 0) {
      await _editCategory(null);
    } else {
      await _editAccount(null);
    }
  }

  Future<void> _editCategory(BkCategory? c) async {
    final name = await showCupertinoModalBottomSheet<String>(
      context: context,
      builder: (context) => _NameEditorSheet(
        title: c == null ? '新增分类' : '编辑分类',
        initial: c?.name ?? '',
        placeholder: '分类名称',
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    final db = DatabaseHelper.instance;
    final bookId = await db.bkGetDefaultBookId();
    final now = DateTime.now();
    if (c == null) {
      await db.createBkCategory(
        BkCategory(
          id: null,
          bookId: bookId,
          type: _catType,
          name: name.trim(),
          iconKey: null,
          sortOrder: _cats.length,
          isActive: true,
          createdAt: now,
          updatedAt: now,
        ),
      );
    } else {
      await db.updateBkCategory(
        BkCategory(
          id: c.id,
          bookId: c.bookId,
          type: c.type,
          name: name.trim(),
          iconKey: c.iconKey,
          sortOrder: c.sortOrder,
          isActive: c.isActive,
          createdAt: c.createdAt,
          updatedAt: now,
        ),
      );
    }
    if (!mounted) return;
    await _refresh();
  }

  Future<void> _toggleCategory(BkCategory c, bool enabled) async {
    final now = DateTime.now();
    await DatabaseHelper.instance.updateBkCategory(
      BkCategory(
        id: c.id,
        bookId: c.bookId,
        type: c.type,
        name: c.name,
        iconKey: c.iconKey,
        sortOrder: c.sortOrder,
        isActive: enabled,
        createdAt: c.createdAt,
        updatedAt: now,
      ),
    );
    if (!mounted) return;
    await _refresh();
  }

  Future<void> _editAccount(BkAccount? a) async {
    final name = await showCupertinoModalBottomSheet<String>(
      context: context,
      builder: (context) => _NameEditorSheet(
        title: a == null ? '新增账户' : '编辑账户',
        initial: a?.name ?? '',
        placeholder: '账户名称',
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    final db = DatabaseHelper.instance;
    final bookId = await db.bkGetDefaultBookId();
    final now = DateTime.now();
    if (a == null) {
      await db.createBkAccount(
        BkAccount(
          id: null,
          bookId: bookId,
          name: name.trim(),
          currency: 'CNY',
          iconKey: null,
          sortOrder: _accounts.length,
          isActive: true,
          createdAt: now,
          updatedAt: now,
        ),
      );
    } else {
      await db.updateBkAccount(
        BkAccount(
          id: a.id,
          bookId: a.bookId,
          name: name.trim(),
          currency: a.currency,
          iconKey: a.iconKey,
          sortOrder: a.sortOrder,
          isActive: a.isActive,
          createdAt: a.createdAt,
          updatedAt: now,
        ),
      );
    }
    if (!mounted) return;
    await _refresh();
  }

  Future<void> _toggleAccount(BkAccount a, bool enabled) async {
    final now = DateTime.now();
    await DatabaseHelper.instance.updateBkAccount(
      BkAccount(
        id: a.id,
        bookId: a.bookId,
        name: a.name,
        currency: a.currency,
        iconKey: a.iconKey,
        sortOrder: a.sortOrder,
        isActive: enabled,
        createdAt: a.createdAt,
        updatedAt: now,
      ),
    );
    if (!mounted) return;
    await _refresh();
  }

  Future<void> _exportCsv() async {
    final month = DateTime(DateTime.now().year, DateTime.now().month, 1);
    final start = month;
    final end = DateTime(month.year, month.month + 1, 1);
    final txs = await DatabaseHelper.instance.readBkTransactions(start: start, end: end, limit: 100000);
    final fmt = DateFormat('yyyy-MM-dd HH:mm');
    final lines = <String>['时间,类型,金额,分类,账户,备注'];
    for (final t in txs) {
      final type = t.type == 'expense' ? '支出' : '收入';
      final note = (t.note ?? '').replaceAll('"', '""');
      final safeNote = '"$note"';
      lines.add('${fmt.format(t.occurredAt)},$type,${t.amount.toStringAsFixed(2)},${t.categoryName ?? ''},${t.accountName ?? ''},$safeNote');
    }
    final csv = lines.join('\n');
    await Share.share(csv, subject: '记账流水_${DateFormat('yyyyMM').format(month)}.csv');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('记账设置'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(CupertinoIcons.back, size: 22),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.more_horiz, size: 24),
            onPressed: _openMenu,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CupertinoActivityIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Tab Selector
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1C1C1E),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      CupertinoSegmentedControl<int>(
                        groupValue: _tab,
                        onValueChanged: (v) {
                          setState(() => _tab = v);
                        },
                        children: const {
                          0: Padding(padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8), child: Text('分类')),
                          1: Padding(padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8), child: Text('账户')),
                        },
                      ),
                      if (_tab == 0) ...[
                        const SizedBox(height: 16),
                        CupertinoSegmentedControl<String>(
                          groupValue: _catType,
                          onValueChanged: (v) async {
                            setState(() => _catType = v);
                            await _refresh();
                          },
                          children: const {
                            'expense': Padding(padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8), child: Text('支出')),
                            'income': Padding(padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8), child: Text('收入')),
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  _tab == 0 ? '分类列表' : '账户列表',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Colors.white),
                ),
                const SizedBox(height: 12),
                if (_tab == 0)
                  _buildCategoryList()
                else
                  _buildAccountList(),
              ],
            ),
    );
  }

  Widget _buildCategoryList() {
    if (_cats.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Center(
          child: Text(
            '还没有分类，点击右上角添加',
            style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 15),
          ),
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (var i = 0; i < _cats.length; i++) ...[
            _buildCategoryItem(_cats[i]),
            if (i < _cats.length - 1)
              Padding(
                padding: const EdgeInsets.only(left: 56),
                child: Divider(height: 1, color: Colors.white.withOpacity(0.08)),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildCategoryItem(BkCategory c) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _editCategory(c),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFF0A84FF).withOpacity(0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(CupertinoIcons.tag, color: Color(0xFF0A84FF), size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  c.name,
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w500),
                ),
              ),
              CupertinoSwitch(
                value: c.isActive,
                onChanged: (v) => _toggleCategory(c, v),
                activeColor: const Color(0xFF0A84FF),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAccountList() {
    if (_accounts.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Center(
          child: Text(
            '还没有账户，点击右上角添加',
            style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 15),
          ),
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (var i = 0; i < _accounts.length; i++) ...[
            _buildAccountItem(_accounts[i]),
            if (i < _accounts.length - 1)
              Padding(
                padding: const EdgeInsets.only(left: 56),
                child: Divider(height: 1, color: Colors.white.withOpacity(0.08)),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildAccountItem(BkAccount a) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _editAccount(a),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFF0A84FF).withOpacity(0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(CupertinoIcons.creditcard, color: Color(0xFF0A84FF), size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  a.name,
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w500),
                ),
              ),
              CupertinoSwitch(
                value: a.isActive,
                onChanged: (v) => _toggleAccount(a, v),
                activeColor: const Color(0xFF0A84FF),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NameEditorSheet extends StatefulWidget {
  final String title;
  final String initial;
  final String placeholder;

  const _NameEditorSheet({
    required this.title,
    required this.initial,
    required this.placeholder,
  });

  @override
  State<_NameEditorSheet> createState() => _NameEditorSheetState();
}

class _NameEditorSheetState extends State<_NameEditorSheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Material(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
                  const Spacer(),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 10),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => Navigator.pop(context, _controller.text),
                    child: const Text('保存'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(16),
              child: CupertinoTextField(
                controller: _controller,
                placeholder: widget.placeholder,
                autofocus: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

