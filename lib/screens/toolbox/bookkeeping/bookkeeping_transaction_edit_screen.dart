import 'package:blurry/blurry.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';

import '../../../db/database_helper.dart';
import '../../../models/bookkeeping/bk_account.dart';
import '../../../models/bookkeeping/bk_category.dart';
import '../../../models/bookkeeping/bk_transaction.dart';
import 'widgets/bk_ui.dart';

class BookkeepingTransactionEditScreen extends StatefulWidget {
  final int? transactionId;

  const BookkeepingTransactionEditScreen({super.key, this.transactionId});

  @override
  State<BookkeepingTransactionEditScreen> createState() => _BookkeepingTransactionEditScreenState();
}

class _BookkeepingTransactionEditScreenState extends State<BookkeepingTransactionEditScreen> {
  bool _loading = true;

  String _type = 'expense';
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  final _amountFocusNode = FocusNode();
  DateTime _occurredAt = DateTime.now();
  bool _isLargeExpense = false;
  bool _isFrequent = true;

  List<BkCategory> _expenseCategories = const [];
  List<BkCategory> _incomeCategories = const [];
  List<BkAccount> _accounts = const [];

  BkCategory? _category;
  BkAccount? _account;
  int? _id;

  @override
  void initState() {
    super.initState();
    _load();
    _requestFocus();
  }

  // Ensure keyboard shows up after frame build for new transaction
  void _requestFocus() {
    if (widget.transactionId == null) {
      // Use a small delay to ensure the widget is fully built and visible
      Future.delayed(const Duration(milliseconds: 300), () {
        if (mounted) {
          FocusScope.of(context).requestFocus(_amountFocusNode);
        }
      });
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    _amountFocusNode.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = DatabaseHelper.instance;
    final bookId = await db.bkGetDefaultBookId();
    final expense = await db.readBkCategories(type: 'expense');
    final income = await db.readBkCategories(type: 'income');
    final accounts = await db.readBkAccounts();
    BkTransaction? existing;
    if (widget.transactionId != null) {
      existing = await db.readBkTransaction(widget.transactionId!);
    }

    if (!mounted) return;

    setState(() {
      _expenseCategories = expense;
      _incomeCategories = income;
      _accounts = accounts;
      _loading = false;
    });

    if (existing != null) {
      final catList = existing.type == 'expense' ? expense : income;
      setState(() {
        _id = existing!.id;
        _type = existing.type;
        _occurredAt = existing.occurredAt;
        _amountController.text = existing.amount.toStringAsFixed(2);
        _noteController.text = existing.note ?? '';
        _isLargeExpense = existing.isLargeExpense;
        _isFrequent = existing.isFrequent;
        _category = catList.firstWhere((c) => c.id == existing!.categoryId, orElse: () => catList.first);
        _account = accounts.firstWhere((a) => a.id == existing!.accountId, orElse: () => accounts.first);
      });
    } else {
      setState(() {
        _category = expense.isNotEmpty ? expense.first : null;
        _account = accounts.isNotEmpty ? accounts.first : null;
      });
    }
  }

  bool get _canSave {
    final amount = double.tryParse(_amountController.text.trim()) ?? 0;
    return !_loading && amount > 0 && _category?.id != null && _account?.id != null;
  }

  Future<void> _pickCategory() async {
    final list = _type == 'expense' ? _expenseCategories : _incomeCategories;
    if (list.isEmpty) return;
    final selected = await showCupertinoModalBottomSheet<BkCategory>(
      context: context,
      builder: (context) => _SimplePickerSheet<BkCategory>(
        title: '选择分类',
        items: list,
        itemTitle: (c) => c.name,
        selectedId: _category?.id,
      ),
    );
    if (selected != null && mounted) {
      setState(() => _category = selected);
    }
  }

  Future<void> _pickAccount() async {
    if (_accounts.isEmpty) return;
    final selected = await showCupertinoModalBottomSheet<BkAccount>(
      context: context,
      builder: (context) => _SimplePickerSheet<BkAccount>(
        title: '选择账户',
        items: _accounts,
        itemTitle: (a) => a.name,
        selectedId: _account?.id,
      ),
    );
    if (selected != null && mounted) {
      setState(() => _account = selected);
    }
  }

  Future<void> _pickDateTime() async {
    final selected = await showCupertinoModalBottomSheet<DateTime>(
      context: context,
      expand: false,
      builder: (context) {
        var tmp = _occurredAt;
        return SafeArea(
          child: SizedBox(
            height: 360,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Row(
                    children: [
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.pop(context),
                        child: const Text('取消'),
                      ),
                      const Spacer(),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.pop(context, tmp),
                        child: const Text('完成'),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: CupertinoDatePicker(
                    mode: CupertinoDatePickerMode.dateAndTime,
                    initialDateTime: _occurredAt,
                    onDateTimeChanged: (v) => tmp = v,
                    use24hFormat: true,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (selected != null && mounted) {
      setState(() => _occurredAt = selected);
    }
  }

  Future<void> _save() async {
    if (!_canSave) return;
    final bookId = await DatabaseHelper.instance.bkGetDefaultBookId();
    final amount = double.parse(_amountController.text.trim());
    final now = DateTime.now();
    final tx = BkTransaction(
      id: _id,
      bookId: bookId,
      type: _type,
      amount: amount,
      categoryId: _category!.id!,
      accountId: _account!.id!,
      occurredAt: _occurredAt,
      note: _noteController.text.trim().isEmpty ? null : _noteController.text.trim(),
      isLargeExpense: _isLargeExpense,
      isFrequent: _isFrequent,
      deletedAt: null,
      createdAt: now,
      updatedAt: now,
    );
    if (_id == null) {
      await DatabaseHelper.instance.createBkTransaction(tx);
    } else {
      await DatabaseHelper.instance.updateBkTransaction(tx);
    }
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    if (_id == null) return;
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('删除这笔？'),
        content: const Text('删除后无法恢复。'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    
    if (confirmed == true) {
      await DatabaseHelper.instance.softDeleteBkTransaction(_id!);
      if (!mounted) return;
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('yyyy-MM-dd HH:mm');
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(_id == null ? '记一笔' : '编辑流水'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(CupertinoIcons.back, size: 22),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: _loading
          ? const Center(child: CupertinoActivityIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Type and Amount Section
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1C1C1E),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      CupertinoSegmentedControl<String>(
                        groupValue: _type,
                        onValueChanged: (v) {
                          setState(() {
                            _type = v;
                            final list = _type == 'expense' ? _expenseCategories : _incomeCategories;
                            _category = list.isNotEmpty ? list.first : null;
                          });
                        },
                        children: const {
                          'expense': Padding(padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8), child: Text('支出')),
                          'income': Padding(padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8), child: Text('收入')),
                        },
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          const Text('金额', style: TextStyle(fontSize: 16, color: Colors.white)),
                          const Spacer(),
                          SizedBox(
                            width: 200,
                            child: CupertinoTextField(
                              controller: _amountController,
                              focusNode: _amountFocusNode,
                              placeholder: '0.00',
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              textAlign: TextAlign.right,
                              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.white),
                              decoration: BoxDecoration(
                                color: const Color(0xFF2C2C2E),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                // Category, Account and Options Section
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF1C1C1E),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      _buildListTile(
                        icon: CupertinoIcons.tag,
                        title: '分类',
                        value: _category?.name ?? '未选择',
                        onTap: _pickCategory,
                        showDivider: true,
                      ),
                      _buildListTile(
                        icon: CupertinoIcons.creditcard,
                        title: '账户',
                        value: _account?.name ?? '未选择',
                        onTap: _pickAccount,
                        showDivider: true,
                      ),
                      _buildToggleTile(
                        icon: CupertinoIcons.money_dollar_circle,
                        title: '大额支出',
                        subtitle: '标记为重要支出项',
                        value: _isLargeExpense,
                        onChanged: (v) => setState(() => _isLargeExpense = v),
                        showDivider: true,
                      ),
                      _buildToggleTile(
                        icon: CupertinoIcons.repeat,
                        title: '经常性支出',
                        subtitle: '标记为常见类型',
                        value: _isFrequent,
                        onChanged: (v) => setState(() => _isFrequent = v),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                // Time and Note Section
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF1C1C1E),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      _buildListTile(
                        icon: CupertinoIcons.time,
                        title: '时间',
                        value: fmt.format(_occurredAt),
                        onTap: _pickDateTime,
                        showDivider: true,
                      ),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: CupertinoTextField(
                          controller: _noteController,
                          placeholder: '备注（可选）',
                          maxLines: 3,
                          style: const TextStyle(color: Colors.white),
                          decoration: BoxDecoration(
                            color: const Color(0xFF2C2C2E),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.all(12),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                // Save Button
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    color: _canSave ? const Color(0xFF0A84FF) : Colors.white.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(16),
                    onPressed: _canSave ? _save : null,
                    child: Text(
                      '保存',
                      style: TextStyle(
                        color: _canSave ? Colors.white : Colors.white.withOpacity(0.35),
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (_id != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF1C1C1E),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: _delete,
                        borderRadius: BorderRadius.circular(16),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Center(
                            child: Text(
                              '删除这笔',
                              style: TextStyle(
                                color: Colors.red.withOpacity(0.9),
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
              ],
            ),
    );
  }

  Widget _buildListTile({
    required IconData icon,
    required String title,
    required String value,
    required VoidCallback onTap,
    bool showDivider = false,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: const Color(0xFF0A84FF)),
                  const SizedBox(width: 12),
                  Text(
                    title,
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                  ),
                  const Spacer(),
                  Text(
                    value,
                    style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 15),
                  ),
                  const SizedBox(width: 4),
                  Icon(CupertinoIcons.chevron_forward, size: 16, color: Colors.white.withOpacity(0.3)),
                ],
              ),
            ),
            if (showDivider)
              Padding(
                padding: const EdgeInsets.only(left: 48),
                child: Divider(height: 1, color: Colors.white.withOpacity(0.08)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildToggleTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    bool showDivider = false,
  }) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 20, color: const Color(0xFF0A84FF)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 13),
                    ),
                  ],
                ),
              ),
              CupertinoSwitch(
                value: value,
                onChanged: onChanged,
                activeColor: const Color(0xFF0A84FF),
              ),
            ],
          ),
        ),
        if (showDivider)
          Padding(
            padding: const EdgeInsets.only(left: 48),
            child: Divider(height: 1, color: Colors.white.withOpacity(0.08)),
          ),
      ],
    );
  }
}

class _SimplePickerSheet<T> extends StatelessWidget {
  final String title;
  final List<T> items;
  final String Function(T) itemTitle;
  final int? selectedId;

  const _SimplePickerSheet({
    required this.title,
    required this.items,
    required this.itemTitle,
    required this.selectedId,
  });

  int? _readId(T item) {
    final v = (item as dynamic).id;
    if (v is int?) return v;
    return null;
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
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  const Spacer(),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => Navigator.pop(context),
                    child: const Text('关闭'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final item = items[index];
                  final id = _readId(item);
                  final selected = id != null && id == selectedId;
                  return ListTile(
                    title: Text(itemTitle(item)),
                    trailing: selected ? const Icon(CupertinoIcons.check_mark, size: 18) : null,
                    onTap: () => Navigator.pop(context, item),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

