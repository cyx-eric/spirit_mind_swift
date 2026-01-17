import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';

import '../../../db/database_helper.dart';
import '../../../models/bookkeeping/bk_balance_sheet.dart';
import 'widgets/bk_ui.dart';

class BookkeepingBalanceSheetScreen extends StatefulWidget {
  const BookkeepingBalanceSheetScreen({super.key});

  @override
  State<BookkeepingBalanceSheetScreen> createState() => _BookkeepingBalanceSheetScreenState();
}

class _BookkeepingBalanceSheetScreenState extends State<BookkeepingBalanceSheetScreen> {
  bool _loading = true;
  DateTime _asOfDate = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  int? _latestSnapshotId;
  final Map<String, TextEditingController> _controllers = {};

  @override
  void initState() {
    super.initState();
    _loadLatest();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadLatest() async {
    setState(() => _loading = true);
    final latest = await DatabaseHelper.instance.readLatestBkBalanceSheetSnapshot();
    if (latest != null) {
      await _loadForDate(latest.asOfDate, snapshotId: latest.id);
      return;
    }
    _ensureControllersWithDefaults();
    if (!mounted) return;
    setState(() {
      _loading = false;
    });
  }

  void _ensureControllersWithDefaults() {
    for (final def in _defs) {
      _controllers.putIfAbsent(def.itemKey, () => TextEditingController(text: '0.00'));
    }
  }

  Future<void> _loadForDate(DateTime date, {int? snapshotId}) async {
    setState(() => _loading = true);
    final snap = snapshotId != null
        ? BkBalanceSheetSnapshot(id: snapshotId, bookId: 0, asOfDate: date, currency: 'CNY', createdAt: date)
        : await DatabaseHelper.instance.readBkBalanceSheetSnapshotByDate(date);
    final id = snap?.id;
    if (id != null) {
      final lines = await DatabaseHelper.instance.readBkBalanceSheetLines(id);
      _ensureControllersWithDefaults();
      for (final l in lines) {
        _controllers[l.itemKey]?.text = l.amount.toStringAsFixed(2);
      }
      if (!mounted) return;
      setState(() {
        _asOfDate = DateTime(date.year, date.month, date.day);
        _latestSnapshotId = id;
        _loading = false;
      });
      return;
    }

    _ensureControllersWithDefaults();
    if (!mounted) return;
    setState(() {
      _asOfDate = DateTime(date.year, date.month, date.day);
      _latestSnapshotId = null;
      _loading = false;
    });
  }

  Future<void> _pickDate() async {
    final selected = await showCupertinoModalBottomSheet<DateTime>(
      context: context,
      builder: (context) {
        var tmp = _asOfDate;
        return SafeArea(
          child: SizedBox(
            height: 320,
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
                    mode: CupertinoDatePickerMode.date,
                    initialDateTime: _asOfDate,
                    onDateTimeChanged: (v) => tmp = v,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (selected != null && mounted) {
      await _loadForDate(selected);
    }
  }

  double _amountOf(String key) {
    final raw = _controllers[key]?.text.trim() ?? '';
    return double.tryParse(raw) ?? 0;
  }

  double _sum(Iterable<String> keys) {
    var total = 0.0;
    for (final k in keys) {
      total += _amountOf(k);
    }
    return total;
  }

  Future<void> _saveSnapshot() async {
    final bookId = await DatabaseHelper.instance.bkGetDefaultBookId();
    final now = DateTime.now();
    final lines = <BkBalanceSheetLine>[];
    for (var i = 0; i < _defs.length; i++) {
      final def = _defs[i];
      final amount = _amountOf(def.itemKey);
      lines.add(
        BkBalanceSheetLine(
          id: null,
          bookId: bookId,
          balanceSheetId: 0,
          side: def.side,
          groupName: def.groupName,
          itemKey: def.itemKey,
          itemName: def.itemName,
          amount: amount < 0 ? 0 : amount,
          sortOrder: def.sortOrder,
          createdAt: now,
        ),
      );
    }
    final id = await DatabaseHelper.instance.createBkBalanceSheetSnapshot(
      asOfDate: _asOfDate,
      currency: 'CNY',
      lines: lines,
    );
    if (!mounted) return;
    setState(() => _latestSnapshotId = id);
    
    await showCupertinoDialog<void>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('已保存'),
        content: const Text('快照已成功保存'),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(context),
            child: const Text('好'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('yyyy-MM-dd');
    final dateLabel = fmt.format(_asOfDate);
    final assetTotal = _sum(_assetKeys);
    final selfUseAssetTotal = _sum(_selfUseAssetKeys);
    final liabilityTotal = _sum(_liabilityKeys);
    final selfUseLiabilityTotal = _sum(_selfUseLiabilityKeys);
    final netWorth = assetTotal - liabilityTotal;
    final excludeSelfUseAsset = assetTotal - selfUseAssetTotal;
    final excludeSelfUseLiability = liabilityTotal - selfUseLiabilityTotal;
    final excludeSelfUseNetWorth = excludeSelfUseAsset - excludeSelfUseLiability;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('资产负债表'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(CupertinoIcons.back, size: 22),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: _loading
          ? const Center(child: CupertinoActivityIndicator())
          : LayoutBuilder(
              builder: (context, c) {
                final twoCols = c.maxWidth >= 960;
                final asset = _buildSide('asset', twoCols);
                final liability = _buildSide('liability', twoCols);
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    // Date Section
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF1C1C1E),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: _pickDate,
                          borderRadius: BorderRadius.circular(16),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                const Icon(CupertinoIcons.calendar, size: 20, color: Color(0xFF0A84FF)),
                                const SizedBox(width: 12),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('快照日期', style: TextStyle(color: Colors.white, fontSize: 16)),
                                    const SizedBox(height: 2),
                                    Text(
                                      dateLabel,
                                      style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 14),
                                    ),
                                  ],
                                ),
                                const Spacer(),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: _latestSnapshotId == null
                                        ? Colors.orange.withOpacity(0.2)
                                        : const Color(0xFF0A84FF).withOpacity(0.2),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    _latestSnapshotId == null ? '无历史' : '最近快照',
                                    style: TextStyle(
                                      color: _latestSnapshotId == null ? Colors.orange : const Color(0xFF0A84FF),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(CupertinoIcons.chevron_forward, size: 16, color: Colors.white.withOpacity(0.3)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    // Summary Cards
                    _buildSummaryCards(assetTotal, liabilityTotal, netWorth),
                    const SizedBox(height: 24),
                    if (twoCols)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: asset),
                          const SizedBox(width: 16),
                          Expanded(child: liability),
                        ],
                      )
                    else ...[
                      asset,
                      const SizedBox(height: 16),
                      liability,
                    ],
                    const SizedBox(height: 24),
                    const Text('关键指标', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Colors.white)),
                    const SizedBox(height: 12),
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF1C1C1E),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        children: [
                          _metricRow('资产合计', assetTotal, isFirst: true),
                          _buildDivider(),
                          _metricRow('负债合计', liabilityTotal),
                          _buildDivider(),
                          _metricRow('净资产合计', netWorth, negativeRed: true),
                          _buildDivider(),
                          _metricRow('负债和净值合计', liabilityTotal + netWorth),
                          _buildDivider(),
                          _metricRow('除自用资产外资产合计', excludeSelfUseAsset),
                          _buildDivider(),
                          _metricRow('除自用资产外负债合计', excludeSelfUseLiability),
                          _buildDivider(),
                          _metricRow('除自用资产外净资产合计', excludeSelfUseNetWorth, negativeRed: true),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    // Save Button
                    SizedBox(
                      width: double.infinity,
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        color: _loading ? Colors.white.withOpacity(0.1) : const Color(0xFF0A84FF),
                        borderRadius: BorderRadius.circular(16),
                        onPressed: _loading ? null : _saveSnapshot,
                        child: Text(
                          '保存快照',
                          style: TextStyle(
                            color: _loading ? Colors.white.withOpacity(0.35) : Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                );
              },
            ),
    );
  }

  Widget _buildSummaryCards(double assetTotal, double liabilityTotal, double netWorth) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildSummaryCard(
                '资产',
                assetTotal,
                CupertinoIcons.arrow_up_circle,
                const LinearGradient(
                  colors: [Color(0xFF86EFAC), Color(0xFF4ADE80)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildSummaryCard(
                '负债',
                liabilityTotal,
                CupertinoIcons.arrow_down_circle,
                const LinearGradient(
                  colors: [Color(0xFFFCA5A5), Color(0xFFF97373)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _buildSummaryCard(
          '净资产',
          netWorth,
          CupertinoIcons.chart_bar_circle,
          LinearGradient(
            colors: netWorth >= 0 ? [const Color(0xFF60A5FA), const Color(0xFF3B82F6)] : [const Color(0xFFFCA5A5), const Color(0xFFF97373)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          isWide: true,
        ),
      ],
    );
  }

  Widget _buildSummaryCard(String label, double value, IconData icon, Gradient gradient, {bool isWide = false}) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: gradient,
        borderRadius: BorderRadius.circular(16),
      ),
      child: isWide
          ? Row(
              children: [
                Icon(icon, size: 32, color: Colors.white.withOpacity(0.9)),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: const TextStyle(color: Colors.white, fontSize: 15)),
                      const SizedBox(height: 4),
                      Text(
                        bkFormatMoney(value),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 28, color: Colors.white.withOpacity(0.9)),
                const SizedBox(height: 12),
                Text(label, style: const TextStyle(color: Colors.white, fontSize: 14)),
                const SizedBox(height: 4),
                Text(
                  bkFormatMoney(value),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildDivider() {
    return Padding(
      padding: const EdgeInsets.only(left: 16),
      child: Divider(height: 1, color: Colors.white.withOpacity(0.08)),
    );
  }

  Widget _metricRow(String title, double value, {bool negativeRed = false, bool isFirst = false}) {
    final v = value;
    final isNeg = v < 0;
    final color = negativeRed && isNeg ? Colors.red.withOpacity(0.9) : Colors.white.withOpacity(0.85);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(child: Text(title)),
          Text(bkFormatMoney(v), style: TextStyle(color: color, fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }

  Widget _buildSide(String side, bool twoCols) {
    final title = side == 'asset' ? '资产' : '负债';
    final groups = <String, List<_BsDef>>{};
    for (final d in _defs.where((e) => e.side == side)) {
      groups.putIfAbsent(d.groupName, () => []).add(d);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Colors.white)),
        const SizedBox(height: 12),
        for (final entry in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(entry.key, style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 13)),
          ),
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFF1C1C1E),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                for (var i = 0; i < entry.value.length; i++) ...[
                  _amountRow(entry.value[i]),
                  if (i < entry.value.length - 1)
                    Padding(
                      padding: const EdgeInsets.only(left: 16),
                      child: Divider(height: 1, color: Colors.white.withOpacity(0.08)),
                    ),
                ],
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A84FF).withOpacity(0.1),
                    borderRadius: const BorderRadius.only(
                      bottomLeft: Radius.circular(16),
                      bottomRight: Radius.circular(16),
                    ),
                  ),
                  child: _subtotalRow(entry.value),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }

  Widget _subtotalRow(List<_BsDef> defs) {
    final total = defs.fold<double>(0, (p, e) => p + _amountOf(e.itemKey));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${defs.first.groupName}合计',
              style: const TextStyle(color: Color(0xFF0A84FF), fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          Text(
            bkFormatMoney(total),
            style: const TextStyle(
              color: Color(0xFF0A84FF),
              fontSize: 16,
              fontWeight: FontWeight.bold,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _amountRow(_BsDef def) {
    final c = _controllers.putIfAbsent(def.itemKey, () => TextEditingController(text: '0.00'));
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: Text(
              def.itemName,
              style: const TextStyle(color: Colors.white, fontSize: 15),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 140,
            child: CupertinoTextField(
              controller: c,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.right,
              style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
              decoration: BoxDecoration(
                color: const Color(0xFF2C2C2E),
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              onChanged: (_) => setState(() {}),
            ),
          ),
        ],
      ),
    );
  }
}

class _BsDef {
  final String side;
  final String groupName;
  final String itemKey;
  final String itemName;
  final int sortOrder;

  const _BsDef({
    required this.side,
    required this.groupName,
    required this.itemKey,
    required this.itemName,
    required this.sortOrder,
  });
}

const _defs = <_BsDef>[
  _BsDef(side: 'asset', groupName: '流动性资产', itemKey: 'cash_and_mmf', itemName: '现金、活存、货基等', sortOrder: 10),

  _BsDef(side: 'asset', groupName: '投资性资产', itemKey: 'bank_wealth', itemName: '银行理财、定存', sortOrder: 20),
  _BsDef(side: 'asset', groupName: '投资性资产', itemKey: 'insurance_cash_value', itemName: '保单现金价值', sortOrder: 21),
  _BsDef(side: 'asset', groupName: '投资性资产', itemKey: 'gold_commodity', itemName: '黄金等商品', sortOrder: 22),
  _BsDef(side: 'asset', groupName: '投资性资产', itemKey: 'bond_funds', itemName: '债券、债券基金', sortOrder: 23),
  _BsDef(side: 'asset', groupName: '投资性资产', itemKey: 'stocks', itemName: '股票', sortOrder: 24),
  _BsDef(side: 'asset', groupName: '投资性资产', itemKey: 'stock_funds', itemName: '股票基金', sortOrder: 25),
  _BsDef(side: 'asset', groupName: '投资性资产', itemKey: 'investment_property', itemName: '投资房产、商铺', sortOrder: 26),
  _BsDef(side: 'asset', groupName: '投资性资产', itemKey: 'other_investment_assets', itemName: '其他投资性资产', sortOrder: 27),

  _BsDef(side: 'asset', groupName: '自用资产', itemKey: 'self_house', itemName: '自住房产', sortOrder: 30),
  _BsDef(side: 'asset', groupName: '自用资产', itemKey: 'car', itemName: '汽车', sortOrder: 31),
  _BsDef(side: 'asset', groupName: '自用资产', itemKey: 'other_self_use_assets', itemName: '其他', sortOrder: 32),

  _BsDef(side: 'liability', groupName: '消费性负债', itemKey: 'credit_card', itemName: '信用卡', sortOrder: 40),
  _BsDef(side: 'liability', groupName: '投资性负债', itemKey: 'borrow_from_friends', itemName: '朋友借款', sortOrder: 50),
  _BsDef(side: 'liability', groupName: '投资性负债', itemKey: 'secured_loans', itemName: '信用、抵押贷款', sortOrder: 51),
  _BsDef(side: 'liability', groupName: '自用性负债', itemKey: 'mortgage', itemName: '房贷', sortOrder: 60),
  _BsDef(side: 'liability', groupName: '自用性负债', itemKey: 'car_loan', itemName: '车贷', sortOrder: 61),
];

final _assetKeys = _defs.where((d) => d.side == 'asset').map((e) => e.itemKey).toList(growable: false);
final _liabilityKeys = _defs.where((d) => d.side == 'liability').map((e) => e.itemKey).toList(growable: false);
final _selfUseAssetKeys = _defs
    .where((d) => d.side == 'asset' && d.groupName == '自用资产')
    .map((e) => e.itemKey)
    .toList(growable: false);
final _selfUseLiabilityKeys = _defs
    .where((d) => d.side == 'liability' && d.groupName == '自用性负债')
    .map((e) => e.itemKey)
    .toList(growable: false);

