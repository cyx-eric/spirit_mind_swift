import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:intl/intl.dart';

import '../../../db/database_helper.dart';
import '../../../models/bookkeeping/bk_transaction.dart';
import 'bookkeeping_balance_sheet_screen.dart';
import 'bookkeeping_settings_screen.dart';
import 'bookkeeping_transaction_edit_screen.dart';
import 'bookkeeping_transactions_screen.dart';
import 'widgets/bk_ui.dart';

class BookkeepingHomeScreen extends StatefulWidget {
  const BookkeepingHomeScreen({super.key});

  @override
  State<BookkeepingHomeScreen> createState() => _BookkeepingHomeScreenState();
}

class _BookkeepingHomeScreenState extends State<BookkeepingHomeScreen> {
  bool _loading = true;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month, 1);
  Map<String, double> _summary = const {'expense': 0, 'income': 0, 'balance': 0};
  List<BkTransaction> _transactions = const [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final summary = await DatabaseHelper.instance.readBkMonthSummary(_month);
    final start = _month;
    final end = DateTime(_month.year, _month.month + 1, 1);
    // 首页只显示最近10条流水，不进行过滤
    final txs = await DatabaseHelper.instance.readBkTransactions(
      start: start,
      end: end,
      limit: 10,
    );
    if (!mounted) return;
    setState(() {
      _summary = summary;
      _transactions = txs;
      _loading = false;
    });
  }

  void _openMenu() {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'bookkeeping-actions',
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
                icon: Icons.list_alt,
                label: '流水明细',
                onTap: () {
                  Navigator.of(dialogContext).pop();
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const BookkeepingTransactionsScreen()),
                  );
                },
              ),
              const Divider(height: 1, color: Colors.white10, indent: 16, endIndent: 16),
              _buildActionRow(
                icon: Icons.account_balance,
                label: '资产负债表',
                onTap: () {
                  Navigator.of(dialogContext).pop();
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const BookkeepingBalanceSheetScreen()),
                  );
                },
              ),
              const Divider(height: 1, color: Colors.white10, indent: 16, endIndent: 16),
              _buildActionRow(
                icon: Icons.settings,
                label: '分类与账户设置',
                onTap: () {
                  Navigator.of(dialogContext).pop();
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const BookkeepingSettingsScreen()),
                  );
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

  Future<void> _add() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const BookkeepingTransactionEditScreen()),
    );
    if (result == true && mounted) {
      await _refresh();
    }
  }

  Future<void> _edit(BkTransaction tx) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => BookkeepingTransactionEditScreen(transactionId: tx.id)),
    );
    if (result == true && mounted) {
      await _refresh();
    }
  }

  Future<void> _delete(BkTransaction tx) async {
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
      if (tx.id == null) return;
      await DatabaseHelper.instance.softDeleteBkTransaction(tx.id!);
      if (!mounted) return;
      await _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final monthLabel = DateFormat('yyyy年M月').format(_month);
    final expense = _summary['expense'] ?? 0;
    final income = _summary['income'] ?? 0;
    final balance = _summary['balance'] ?? 0;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('记账'),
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
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              monthLabel,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white),
            ),
            const SizedBox(height: 16),
            _buildSummaryCards(expense, income, balance),
            const SizedBox(height: 24),
            const Text(
              '最近流水',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Colors.white),
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Center(child: Padding(padding: EdgeInsets.all(24), child: CupertinoActivityIndicator()))
            else if (_transactions.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Center(
                  child: Text(
                    '还没有流水，先记第一笔吧',
                    style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 15),
                  ),
                ),
              )
            else
              _buildTransactionList(),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add, size: 24),
        label: const Text('记一笔', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        backgroundColor: const Color(0xFF0A84FF),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }

  Widget _buildSummaryCards(double expense, double income, double balance) {
    return Row(
      children: [
        Expanded(
          child: _buildSummaryCard(
            '支出',
            expense,
            CupertinoIcons.arrow_down_circle,
            const LinearGradient(
              colors: [Color(0xFFFCA5A5), Color(0xFFF97373)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildSummaryCard(
            '收入',
            income,
            CupertinoIcons.arrow_up_circle,
            const LinearGradient(
              colors: [Color(0xFF86EFAC), Color(0xFF4ADE80)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryCard(String label, double amount, IconData icon, Gradient gradient) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: gradient,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.25),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: Colors.white, size: 20),
              ),
              Text(
                bkFormatMoney(amount),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTransactionList() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: _buildTransactionRows(),
      ),
    );
  }

  List<Widget> _buildTransactionRows() {
    final fmtDate = DateFormat('M月d日');
    final fmtTime = DateFormat('HH:mm');
    String? currentDay;
    final rows = <Widget>[];
    for (final tx in _transactions) {
      final dayKey = DateFormat('yyyy-MM-dd').format(tx.occurredAt);
      if (dayKey != currentDay) {
        currentDay = dayKey;
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              fmtDate.format(tx.occurredAt),
              style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        );
      }

      final sign = tx.type == 'expense' ? '-' : '+';
      final color = tx.type == 'expense' ? const Color(0xFFF97373) : const Color(0xFF4ADE80);
      final amount = '$sign${bkFormatMoney(tx.amount)}';
      final subtitle = '${tx.accountName ?? ''} · ${fmtTime.format(tx.occurredAt)}${(tx.note ?? '').isEmpty ? '' : ' · ${tx.note}'}';

      rows.add(
        Material(
          color: Colors.transparent,
          child: Slidable(
            key: Key('bk_tx_${tx.id ?? 0}'),
            endActionPane: ActionPane(
              motion: const ScrollMotion(),
              children: [
                SlidableAction(
                  onPressed: (_) => _delete(tx),
                  backgroundColor: const Color(0xFFFE4A49),
                  foregroundColor: Colors.white,
                  icon: Icons.delete,
                  label: '删除',
                ),
              ],
            ),
            child: InkWell(
              onTap: () => _edit(tx),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: color.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(CupertinoIcons.tag, color: color, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tx.categoryName ?? '未分类',
                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w500),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 13),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      amount,
                      style: TextStyle(
                        color: color,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      if (tx != _transactions.last) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(left: 68),
            child: Divider(height: 1, color: Colors.white.withOpacity(0.08)),
          ),
        );
      }
    }
    return rows;
  }
}

