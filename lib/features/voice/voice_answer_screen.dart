import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/providers.dart';
import '../../core/utils/money.dart';
import '../../core/utils/qty.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../data/repositories/warehouse_repository.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../voice/nlp/assistant_action.dart';

class VoiceAnswerScreen extends ConsumerStatefulWidget {
  const VoiceAnswerScreen({super.key, required this.action});
  final AssistantAction action;

  @override
  ConsumerState<VoiceAnswerScreen> createState() => _VoiceAnswerScreenState();
}

class _VoiceAnswerScreenState extends ConsumerState<VoiceAnswerScreen> {
  late Future<Object?> _dataFuture;
  final Map<String, Future<Uint8List?>> _imageFutures = {};

  @override
  void initState() {
    super.initState();
    _dataFuture = _load();
  }

  @override
  void didUpdateWidget(covariant VoiceAnswerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.action != widget.action) {
      _dataFuture = _load();
    }
  }

  Future<Uint8List?> _imageFuture(String productId) => _imageFutures.putIfAbsent(
    productId, () => ref.read(productRepositoryProvider).imageBytesOf(productId),
  );

  Future<Object?> _load() async {
    final products = ref.read(productRepositoryProvider);
    final parties = ref.read(partyRepositoryProvider);
    final reports = ref.read(reportRepositoryProvider);
    switch (widget.action.type) {
      case AssistantActionType.productStock:
        if (widget.action.productId == null) return null;
        return products.getRow(widget.action.productId!);
      case AssistantActionType.supplierBalance:
      case AssistantActionType.customerBalance:
      case AssistantActionType.openParty:
        if (widget.action.partyId == null || widget.action.partyKind == null) return null;
        return parties.get(widget.action.partyKind!, widget.action.partyId!);
      case AssistantActionType.supplierLots:
        if (widget.action.partyId == null) return const <BatchRow>[];
        return products.getSupplierBatches(widget.action.partyId!);
      case AssistantActionType.supplierPurchaseHistory:
        if (widget.action.partyId == null) return null;
        return products.getSupplierPurchaseHistory(widget.action.partyId!);
      case AssistantActionType.productSources:
        if (widget.action.productId == null) return const <BatchRow>[];
        return products.getBatches(widget.action.productId!);
      case AssistantActionType.expiryAlerts:
        return products.getExpiryAlerts();
      case AssistantActionType.lowStock:
        return products.getLowStock();
      case AssistantActionType.salesSummary:
        return reports.trade(sales: true, range: DateRange.today());
      case AssistantActionType.purchaseSummary:
        return reports.trade(sales: false, range: DateRange.today());
      case AssistantActionType.profitSummary:
        return reports.profit(DateRange.today());
      case AssistantActionType.warehouseStock:
        if (widget.action.warehouseId == null) return null;
        return ref.read(warehouseRepositoryProvider).products(widget.action.warehouseId!);
      case AssistantActionType.expenseSummary:
        final now = DateTime.now();
        final start = DateTime(now.year, now.month, now.day);
        return ref.read(expenseRepositoryProvider).total(from: start, to: start.add(const Duration(days: 1)));
      case AssistantActionType.createExpense:
      case AssistantActionType.startStockTransfer:
      case AssistantActionType.createWarehouse:
      case AssistantActionType.activateWarehouse:
        return null;
      default:
        return null;
    }
  }

  String get _title => switch (widget.action.type) {
        AssistantActionType.productStock => 'Product stock',
        AssistantActionType.supplierBalance => 'Supplier account',
        AssistantActionType.customerBalance => 'Customer account',
        AssistantActionType.supplierLots => 'Supplier-wise stock',
        AssistantActionType.supplierPurchaseHistory => 'Supplier purchase history',
        AssistantActionType.productSources => 'Product purchase sources',
        AssistantActionType.expiryAlerts => 'Expiry alerts',
        AssistantActionType.lowStock => 'Low stock',
        AssistantActionType.salesSummary => "Today's sales",
        AssistantActionType.purchaseSummary => "Today's purchases",
        AssistantActionType.profitSummary => "Today's profit",
        AssistantActionType.expenseSummary => "Today's expenses",
        AssistantActionType.warehouseStock => '${widget.action.warehouseToName ?? 'Godown'} stock',
        AssistantActionType.openParty => 'Party account',
        _ => 'Assistant result',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: FutureBuilder<Object?>(
        future: _dataFuture,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('Could not get this information: ${snap.error}')));
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final data = snap.data;
          if (data == null) return const EmptyState(icon: Icons.search_off, message: 'I could not find a matching record. Check the name or open the relevant list.');
          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
            children: [
              Panel(
                color: AppColors.blueBg,
                borderColor: AppColors.blue.withAlpha(50),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Row(children: [Icon(Icons.graphic_eq_rounded, color: AppColors.blue, size: 18), SizedBox(width: 7), Text('Understood command', style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.navy))]),
                  const SizedBox(height: 5),
                  Text('“${widget.action.transcript}”', style: const TextStyle(fontSize: 13, color: AppColors.textMuted)),
                  const SizedBox(height: 7),
                  const Text('Read-only answer • No stock or payment was changed', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.blue)),
                ]),
              ),
              const SizedBox(height: 12),
              if (data is ProductRow) _product(context, data),
              if (data is PartyRow) _party(context, data),
              if (data is List<BatchRow>) _lots(context, data),
              if (data is SupplierPurchaseHistory) _supplierHistory(context, data),
              if (data is List<ProductRow>) _products(data),
              if (data is TradeSummary) _trade(data),
              if (data is ProfitSummary) _profit(data),
              if (data is int) _expenseTotal(data),
              if (data is List<WarehouseProductBalance>) _warehouseProducts(data),
            ],
          );
        },
      ),
    );
  }

  Widget _product(BuildContext context, ProductRow p) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FutureBuilder<Uint8List?>(
          future: _imageFuture(p.id),
          builder: (context, snap) => snap.data == null ? const SizedBox.shrink() : Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.memory(snap.data!, height: 170, fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const SizedBox(height: 60, child: Icon(Icons.broken_image_outlined)))),
          ),
        ),
        Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.navy)),
          const SizedBox(height: 8),
          Text('${Qty.format(p.stockMilli)} ${p.baseUnit}', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: AppColors.emerald)),
          const Text('Available stock', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
          const Divider(height: 22),
          if (p.defaultUnit != null) LabelValue('Selling price', '${Money.format(p.defaultUnit!.salePricePaise, trimZeros: true)} / ${p.defaultUnit!.name}'),
          if (p.defaultUnit != null) LabelValue('Purchase cost', '${Money.format(p.defaultUnit!.costPricePaise, trimZeros: true)} / ${p.defaultUnit!.name}'),
          if (p.lowStockMilli > 0) LabelValue('Low-stock alert at', '${Qty.format(p.lowStockMilli)} ${p.baseUnit}'),
        ])),
        const SizedBox(height: 9),
        FilledButton.icon(onPressed: () => context.push('/product/${p.id}'), icon: const Icon(Icons.open_in_new), label: const Text('Open product details')),
      ]);

  Widget _party(BuildContext context, PartyRow p) {
    final supplier = p.kind == PartyKind.supplier;
    final due = p.balancePaise > 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(p.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.navy)),
        if (p.phone?.isNotEmpty == true) Text(p.phone!, style: const TextStyle(color: AppColors.textMuted)),
        const SizedBox(height: 12),
        Text(supplier ? (due ? 'Payable to supplier' : 'Supplier advance / settled') : (due ? 'Customer outstanding' : 'Customer advance / settled'), style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
        MoneyText(p.balancePaise.abs(), size: 28, color: due ? AppColors.warning : AppColors.emerald),
      ])),
      const SizedBox(height: 9),
      FilledButton.icon(onPressed: () => context.push('/party/${p.kind.name}/${p.id}'), icon: const Icon(Icons.open_in_new), label: const Text('Open full account ledger')),
      if (supplier) OutlinedButton.icon(onPressed: () => context.push('/supplier/${p.id}/stock'), icon: const Icon(Icons.inventory_2_outlined), label: const Text('See products and remaining lots')),
    ]);
  }

  Widget _lots(BuildContext context, List<BatchRow> rows) {
    if (rows.isEmpty) return const EmptyState(icon: Icons.inventory_2_outlined, message: 'No remaining supplier lots were found.');
    final totalValue = rows.fold<int>(0, (sum, lot) => sum + lot.unitCostPaise * lot.balanceMilli ~/ 1000);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Panel(child: Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Value of remaining lots', style: TextStyle(color: AppColors.textMuted, fontSize: 11)), MoneyText(totalValue, size: 23)])), Text('${rows.length} lots', style: const TextStyle(fontWeight: FontWeight.w800))])),
      const SizedBox(height: 8),
      for (final lot in rows) Panel(
        padding: const EdgeInsets.all(12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FutureBuilder<Uint8List?>(
            future: _imageFuture(lot.productId),
            builder: (context, snap) => Container(
              width: 54,
              height: 54,
              margin: const EdgeInsets.only(right: 10),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(10)),
              child: snap.data == null
                  ? const Icon(Icons.inventory_2_outlined, color: AppColors.textMuted)
                  : Image.memory(snap.data!, fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined)),
            ),
          ),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(lot.productName, style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.navy)),
            Text('Lot ${lot.batchNo}  •  received ${Qty.format(lot.qtyReceivedMilli)} ${lot.baseUnit}  •  ${Qty.format(lot.balanceMilli)} remaining', style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.emerald, fontSize: 12)),
            const SizedBox(height: 4),
            Text([
              if (lot.supplierName != null) lot.supplierName!,
              if (lot.purchaseInvoice != null) lot.purchaseInvoice!,
              'Received ${Fmt.date(lot.receivedAt)}',
              'Cost ${Money.format(lot.unitCostPaise, trimZeros: true)}/${lot.baseUnit}',
              if (lot.expiry != null) 'Expiry ${Fmt.date(lot.expiry!)}',
            ].join('  •  '), style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
          ])),
        ]),
      ),
    ]);
  }

  Widget _supplierHistory(BuildContext context, SupplierPurchaseHistory data) {
    final history = data.summary;
    if (history.invoiceCount == 0) {
      return const EmptyState(icon: Icons.receipt_long_outlined, message: 'No purchase invoices are linked to this supplier yet.');
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LabelValue('Purchase invoices', '${history.invoiceCount}'),
        LabelValue('Purchase value', Money.format(history.purchaseValuePaise)),
        LabelValue('Purchase returns', Money.format(history.returnValuePaise)),
        const Divider(height: 18),
        LabelValue('Net purchase value', Money.format(history.netValuePaise)),
      ])),
      const SizedBox(height: 9),
      const Text('Product-wise purchased quantities', style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.navy)),
      const SizedBox(height: 7),
      for (final row in history.products) Panel(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(row.productName, style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.navy)),
          const SizedBox(height: 4),
          LabelValue('Purchased', '${Qty.format(row.purchasedMilli)} ${row.baseUnit}'),
          if (row.returnedMilli > 0) LabelValue('Returned', '${Qty.format(row.returnedMilli)} ${row.baseUnit}'),
          LabelValue('Net purchased', '${Qty.format(row.netPurchasedMilli)} ${row.baseUnit}'),
          LabelValue('Net stock cost', Money.format(row.netValuePaise)),
        ]),
      ),
      if (data.lots.isNotEmpty) ...[
        const SizedBox(height: 12),
        const SectionTitle('Every original purchase lot', icon: Icons.inventory_2_outlined),
        _lots(context, data.lots),
      ],
    ]);
  }

  Widget _products(List<ProductRow> rows) {
    if (rows.isEmpty) return const EmptyState(icon: Icons.check_circle_outline, message: 'No products are currently below their low-stock threshold.');
    return Column(children: [for (final p in rows) Panel(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(children: [Expanded(child: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w800))), Text('${Qty.format(p.stockMilli)} ${p.baseUnit}', style: const TextStyle(color: AppColors.warning, fontWeight: FontWeight.w900))]),
    )]);
  }

  Widget _profit(ProfitSummary summary) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Gross profit', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
          MoneyText(summary.profitPaise, size: 26, color: summary.profitPaise >= 0 ? AppColors.emerald : AppColors.error),
          LabelValue('Sales revenue (ex-GST)', Money.format(summary.revenuePaise)),
          LabelValue('Cost of goods sold', Money.format(summary.costPaise)),
          LabelValue('Operating expenses', Money.format(summary.expensesPaise)),
          const Divider(),
          const Text('Estimated net profit', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
          MoneyText(summary.netProfitPaise, size: 30, color: summary.netProfitPaise >= 0 ? AppColors.emerald : AppColors.error),
          LabelValue('Gross margin', '${summary.marginPct.toStringAsFixed(1)}%'),
        ])),
        const SizedBox(height: 8),
        if (summary.items.isNotEmpty) Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Profit by product', style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.navy)),
          for (final item in summary.items) ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(item.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('Revenue ${Money.format(item.revenuePaise)} • Cost ${Money.format(item.costPaise)}'),
            trailing: MoneyText(item.profitPaise, size: 14, color: item.profitPaise >= 0 ? AppColors.emerald : AppColors.error),
          ),
        ])),
        const Padding(padding: EdgeInsets.only(top: 8), child: Text('Net profit subtracts only expenses recorded in this app. Unrecorded costs, depreciation and tax/accounting adjustments are not included.', style: TextStyle(color: AppColors.textMuted, fontSize: 11))),
      ]);

  Widget _warehouseProducts(List<WarehouseProductBalance> rows) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (rows.isEmpty) const EmptyState(icon: Icons.inventory_2_outlined, message: 'No stock is recorded in this godown.'),
      for (final row in rows) Panel(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(children: [
          Expanded(child: Text(row.productName, style: const TextStyle(fontWeight: FontWeight.w800))),
          Text('${Qty.format(row.balanceMilli)} ${row.baseUnit}', style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.emerald)),
        ]),
      ),
    ],
  );

  Widget _expenseTotal(int amount) => Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    const Text('Expenses recorded today', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
    MoneyText(amount, size: 30, color: AppColors.warning),
    const Text('Read-only total. No expense was added or changed.', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
    const SizedBox(height: 8),
    FilledButton.icon(onPressed: () => context.push('/expenses'), icon: const Icon(Icons.receipt_long_outlined), label: const Text('Open expense register')),
  ]));

  Widget _trade(TradeSummary summary) => Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.navy)),
        const SizedBox(height: 10),
        LabelValue('Bills', '${summary.bills}'),
        LabelValue('Gross', Money.format(summary.gross)),
        LabelValue('Returns', '- ${Money.format(summary.returns)}'),
        LabelValue('Net', Money.format(summary.net)),
        LabelValue('Discount', Money.format(summary.discount)),
        LabelValue('GST', Money.format(summary.tax)),
      ]));
}
