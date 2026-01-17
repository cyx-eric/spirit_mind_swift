import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:intl/intl.dart';

import '../../../db/database_helper.dart';
import '../../../models/bookkeeping/bk_transaction.dart';
import 'bookkeeping_transaction_edit_screen.dart';
import 'widgets/bk_ui.dart';

class BookkeepingTransactionsScreen extends StatefulWidget {
  const BookkeepingTransactionsScreen({super.key});

  @override
  State<BookkeepingTransactionsScreen> createState() => _BookkeepingTransactionsScreenState();
}

class _BookkeepingTransactionsScreenState extends State<BookkeepingTransactionsScreen> {
  bool _loading = true;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  List<BkTransaction> _transactions = [];
  String _type = 'all';
  String _keyword = '';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final start = DateTime(_month.year, _month.month, 1);
    final end = DateTime(_month.year, _month.month + 1, 0, 23, 59, 59);
    final txs = await DatabaseHelper.instance.readBkTransactions(
      start: start,
      end: end,
      type: _type == 'all' ? null : _type,
      keyword: _keyword.trim().isEmpty ? null : _keyword.trim(),
    );
    if (!mounted) return;
    setState(() {
      _transactions = txs;
      _loading = false;
    });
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

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('流水明细'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(CupertinoIcons.back, size: 22),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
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
            _buildFilterSection(),
            const SizedBox(height: 16),
            const Text(
              '流水列表',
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
                    '没有找到流水记录',
                    style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 15),
                  ),
                ),
              )
            else
              _buildTransactionList(),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: CupertinoSearchTextField(
                  onChanged: (v) {
                    setState(() => _keyword = v);
                  },
                  onSubmitted: (_) => _refresh(),
                  placeholder: '搜索备注',
                  backgroundColor: const Color(0xFF2C2C2E),
                  prefixIcon: const Icon(CupertinoIcons.search, color: Color(0xFF8E8E93)),
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          CupertinoSegmentedControl<String>(
            groupValue: _type,
            onValueChanged: (v) {
              setState(() => _type = v);
              _refresh();
            },
            children: const {
              'all': Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text('全部')),
              'expense': Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text('支出')),
              'income': Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text('收入')),
            },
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
