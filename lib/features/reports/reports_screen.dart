import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/utils/qty.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';

/// Emits a new number whenever any table changes, so reports refresh after each bill.
final dbTickProvider = StreamProvider.autoDispose<int>((ref) async* {
  final db = ref.watch(databaseProvider);
  var n = 0;
  yield n;
  await for (final _ in db.tableUpdates()) {
    yield ++n;
  }
});

final tradeProvider = FutureProvider.autoDispose.family<TradeSummary, (bool, DateRange)>((ref, key) {
  ref.watch(dbTickProvider);
  return ref.watch(reportRepositoryProvider).trade(sales: key.$1, range: key.$2);
});

final profitProvider = FutureProvider.autoDispose.family<ProfitSummary, DateRange>((ref, range) {
  ref.watch(dbTickProvider);
  return ref.watch(reportRepositoryProvider).profit(range);
});

enum _Preset { today, week, month, thisMonth, custom }

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  _Preset _preset = _Preset.week;
  DateRange _range = DateRange.lastDays(7);

  void _setPreset(_Preset p) async {
    final now = DateTime.now();
    switch (p) {
      case _Preset.today:
        _range = DateRange.today();
      case _Preset.week:
        _range = DateRange.lastDays(7);
      case _Preset.month:
        _range = DateRange.lastDays(30);
      case _Preset.thisMonth:
        _range = DateRange(DateTime(now.year, now.month, 1), DateTime(now.year, now.month + 1, 1));
      case _Preset.custom:
        final r = await showDateRangePicker(
          context: context,
          firstDate: DateTime(now.year - 5),
          lastDate: DateTime(now.year + 1),
          initialDateRange: DateTimeRange(start: _range.from, end: _range.to.subtract(const Duration(days: 1))),
        );
        if (r == null) return;
        _range = DateRange(DateTime(r.start.year, r.start.month, r.start.day), DateTime(r.end.year, r.end.month, r.end.day).add(const Duration(days: 1)));
    }
    setState(() => _preset = p);
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.t('nav_reports')),
          bottom: TabBar(
            indicatorColor: AppColors.blue,
            indicatorWeight: 3,
            labelColor: AppColors.blue,
            unselectedLabelColor: AppColors.textMuted,
            labelStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
            tabs: [Tab(text: context.t('tab_sales')), Tab(text: context.t('tab_purchases')), Tab(text: context.t('tab_profit'))],
          ),
        ),
        body: Column(children: [
          SizedBox(
            height: 54,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 8, 12, 6), children: [
              for (final e in const {
                _Preset.today: 'range_today',
                _Preset.week: 'range_7',
                _Preset.month: 'range_30',
                _Preset.thisMonth: 'range_month',
                _Preset.custom: 'range_custom',
              }.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(label: Text(context.t(e.value)), selected: _preset == e.key, onSelected: (_) => _setPreset(e.key)),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text('${Fmt.date(_range.from)}  →  ${Fmt.date(_range.to.subtract(const Duration(days: 1)))}', style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w700)),
          ),
          Expanded(
            child: TabBarView(children: [
              _TradeTab(sales: true, range: _range),
              _TradeTab(sales: false, range: _range),
              _ProfitTab(range: _range),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _TradeTab extends ConsumerWidget {
  const _TradeTab({required this.sales, required this.range});
  final bool sales;
  final DateRange range;

  Future<void> _export(BuildContext context, WidgetRef ref, TradeSummary s) async {
    try {
      final svc = ref.read(exportServiceProvider);
      final f = await svc.writeXlsx(
        fileName: '${sales ? 'sales' : 'purchases'}_${Fmt.isoDay(range.from)}_${Fmt.isoDay(range.to.subtract(const Duration(days: 1)))}.xlsx',
        sheetName: sales ? 'Sales' : 'Purchases',
        headers: ['Invoice', 'Date', 'Type', 'Party', 'Net amount (Rs)', 'Payment movement (Rs)', 'Open balance (Rs)'],
        rows: [
          for (final r in s.rows)
            [
              r.invoiceNo,
              Fmt.isoDay(r.createdAt),
              r.type.code,
              r.partyName ?? '',
              (r.type == TxnType.saleReturn || r.type == TxnType.purchaseReturn ? -r.totalPaise : r.totalPaise) / 100,
              (r.type == TxnType.saleReturn || r.type == TxnType.purchaseReturn ? -r.paidPaise : r.paidPaise) / 100,
              (r.type == TxnType.saleReturn || r.type == TxnType.purchaseReturn) ? 0 : (r.totalPaise - r.paidPaise) / 100,
            ]
        ],
      );
      await svc.shareFile(f);
    } catch (e) {
      if (context.mounted) toast(context, friendlyError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(tradeProvider((sales, range)));
    return AsyncBody<TradeSummary>(
      value: async,
      builder: (s) {
        if (s.rows.isEmpty) return EmptyState(icon: Icons.bar_chart, message: context.t('no_data_range'));
        final daily = s.daily.length > 31 ? s.daily.sublist(s.daily.length - 31) : s.daily;
        return ListView(padding: const EdgeInsets.all(12), children: [
          Panel(
            child: Column(children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(context.t(sales ? 'net_sales' : 'net_purchases'), style: const TextStyle(color: AppColors.textMuted)),
                TextButton.icon(onPressed: () => _export(context, ref, s), icon: const Icon(Icons.table_chart_outlined, size: 18), label: Text(context.t('export_excel'))),
              ]),
              Align(alignment: Alignment.centerLeft, child: MoneyText(s.net, size: 30)),
              const Divider(),
              LabelValue('${context.t(sales ? 'tab_sales' : 'tab_purchases')} (${s.bills})', Money.format(s.gross)),
              LabelValue(context.t('returns'), '- ${Money.format(s.returns)}'),
              if (s.discount > 0) LabelValue(context.t('discount'), Money.format(s.discount)),
              if (s.tax > 0) LabelValue(context.t('gst'), Money.format(s.tax)),
              for (final e in s.byMode.entries) LabelValue('${context.t(sales ? 'collected' : 'paid_out')} • ${context.t(PayMode.fromCode(e.key).labelKey)}', Money.format(e.value)),
            ]),
          ),
          if (daily.length > 1) ...[
            SectionTitle(context.t('daily')),
            Panel(
              child: SizedBox(
                height: 180,
                child: BarChart(BarChartData(
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 26,
                        getTitlesWidget: (v, meta) {
                          final i = v.toInt();
                          if (i < 0 || i >= daily.length) return const SizedBox.shrink();
                          if (daily.length > 10 && i % 3 != 0) return const SizedBox.shrink();
                          return Padding(padding: const EdgeInsets.only(top: 6), child: Text(daily[i].day.substring(8), style: const TextStyle(fontSize: 10)));
                        },
                      ),
                    ),
                  ),
                  barGroups: [
                    for (var i = 0; i < daily.length; i++)
                      BarChartGroupData(x: i, barRods: [
                        BarChartRodData(toY: daily[i].amountPaise / 100, color: sales ? AppColors.blue : AppColors.navy, width: daily.length > 15 ? 6 : 14, borderRadius: BorderRadius.circular(2)),
                      ]),
                  ],
                )),
              ),
            ),
          ],
          if (s.top.isNotEmpty) ...[
            SectionTitle(context.t('top_products')),
            Panel(
              padding: EdgeInsets.zero,
              child: Column(children: [
                for (final t in s.top)
                  ListTile(
                    dense: true,
                    title: Text(t.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('${Qty.format(t.qtyBaseMilli)} ${t.baseUnit}'),
                    trailing: MoneyText(t.amountPaise, size: 15),
                  ),
              ]),
            ),
          ],
          SectionTitle(context.t('transactions')),
          Panel(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (final r in s.rows)
                ListTile(
                  dense: true,
                  title: Text(r.partyName ?? context.t(r.type.labelKey), style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${r.invoiceNo} • ${Fmt.dateTime(r.createdAt)}'),
                  trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(
                      '${r.type == TxnType.saleReturn || r.type == TxnType.purchaseReturn ? '−' : ''}${Money.format(r.totalPaise, trimZeros: true)}',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: r.type == TxnType.saleReturn || r.type == TxnType.purchaseReturn ? AppColors.error : AppColors.text),
                    ),
                    if (r.type != TxnType.saleReturn && r.type != TxnType.purchaseReturn && r.totalPaise > r.paidPaise)
                      Text('${context.t('due')}: ${Money.format(r.totalPaise - r.paidPaise, trimZeros: true)}', style: const TextStyle(fontSize: 11, color: AppColors.warning)),
                  ]),
                  onTap: () => context.push('/receipt/${r.id}'),
                ),
            ]),
          ),
          const SizedBox(height: 20),
        ]);
      },
    );
  }
}

class _ProfitTab extends ConsumerWidget {
  const _ProfitTab({required this.range});
  final DateRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(profitProvider(range));
    return AsyncBody<ProfitSummary>(
      value: async,
      builder: (p) {
        if (p.items.isEmpty && p.revenuePaise == 0 && p.expensesPaise == 0) return EmptyState(icon: Icons.trending_up, message: context.t('no_data_range'));
        return ListView(padding: const EdgeInsets.all(12), children: [
          Panel(
            color: p.profitPaise >= 0 ? AppColors.successBg : AppColors.errorBg,
            borderColor: p.profitPaise >= 0 ? AppColors.emerald : AppColors.error,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Gross profit', style: TextStyle(color: AppColors.textMuted)),
              MoneyText(p.profitPaise, size: 26, color: p.profitPaise >= 0 ? AppColors.emerald : AppColors.error),
              const Divider(),
              const Text('Operating expenses', style: TextStyle(color: AppColors.textMuted)),
              MoneyText(p.expensesPaise, size: 20, color: AppColors.warning),
              const Divider(),
              const Text('Estimated net profit', style: TextStyle(color: AppColors.textMuted)),
              MoneyText(p.netProfitPaise, size: 32, color: p.netProfitPaise >= 0 ? AppColors.emerald : AppColors.error),
              Text('${context.t('margin')}: ${p.marginPct.toStringAsFixed(1)}%', style: const TextStyle(fontWeight: FontWeight.w600)),
              const Divider(),
              LabelValue(context.t('revenue_ex_gst'), Money.format(p.revenuePaise)),
              LabelValue(context.t('cost_of_goods'), Money.format(p.costPaise)),
            ]),
          ),
          const SizedBox(height: 8),
          const Text('Net profit here means gross profit minus recorded operating expenses only. Unrecorded costs, tax liabilities, depreciation and other accounting adjustments are not included.', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
          SectionTitle(context.t('profit_by_product')),
          Panel(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (final i in p.items)
                ListTile(
                  dense: true,
                  title: Text(i.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${context.t('revenue')}: ${Money.format(i.revenuePaise, trimZeros: true)}  •  ${context.t('cost')}: ${Money.format(i.costPaise, trimZeros: true)}'),
                  trailing: MoneyText(i.profitPaise, size: 15, color: i.profitPaise >= 0 ? AppColors.emerald : AppColors.error),
                ),
            ]),
          ),
          const SizedBox(height: 20),
        ]);
      },
    );
  }
}
