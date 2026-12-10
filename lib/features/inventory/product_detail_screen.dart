import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/utils/qty.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../data/repositories/product_repository.dart';
import '../../domain/models.dart';
import 'inventory_screen.dart' show stockLabel;
import 'stock_ledger_screen.dart';

class ProductDetailScreen extends ConsumerWidget {
  const ProductDetailScreen({super.key, required this.productId});
  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(productRepositoryProvider);
    return StreamBuilder<ProductRow?>(
      stream: repo.watchOne(productId),
      builder: (context, snap) {
        final p = snap.data;
        if (snap.connectionState == ConnectionState.waiting && p == null) {
          return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
        }
        if (p == null) {
          return Scaffold(appBar: AppBar(), body: EmptyState(icon: Icons.search_off, message: context.t('not_found')));
        }
        return DefaultTabController(
          length: 3,
          child: Scaffold(
            appBar: AppBar(
              title: Text(p.name),
              actions: [
                IconButton(tooltip: context.t('edit'), icon: const Icon(Icons.edit_outlined), onPressed: () => context.push('/product/$productId/edit')),
                PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'hide') {
                      final ok = await confirmDialog(context, title: context.t('hide_product'), message: context.t('hide_product_q'));
                      if (ok) {
                        await repo.setActive(productId, false);
                        if (context.mounted) context.pop();
                      }
                    }
                  },
                  itemBuilder: (_) => [PopupMenuItem(value: 'hide', child: Text(context.t('hide_product')))],
                ),
              ],
              bottom: TabBar(
                indicatorColor: AppColors.blue,
                labelColor: AppColors.blue,
                unselectedLabelColor: AppColors.textMuted,
                tabs: [Tab(text: context.t('tab_overview')), Tab(text: context.t('tab_batches')), Tab(text: context.t('tab_ledger'))],
              ),
            ),
            body: TabBarView(children: [
              _Overview(p: p, repo: repo),
              _Batches(productId: productId),
              LedgerList(productId: productId),
            ]),
          ),
        );
      },
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.p, required this.repo});
  final ProductRow p;
  final ProductRepository repo;

  @override
  Widget build(BuildContext context) {
    final out = p.stockMilli <= 0;
    return ListView(padding: const EdgeInsets.all(12), children: [
      FutureBuilder<Uint8List?>(
        future: repo.imageBytesOf(p.id),
        builder: (context, snap) => snap.data == null
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Image.memory(snap.data!, height: 190, width: double.infinity, fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const SizedBox(height: 70, child: Center(child: Icon(Icons.broken_image_outlined)))),
                ),
              ),
      ),
      Panel(
        color: out ? AppColors.errorBg : (p.isLow ? AppColors.warningBg : Colors.white),
        borderColor: out ? AppColors.error : (p.isLow ? AppColors.warning : AppColors.border),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.t('in_stock'), style: const TextStyle(color: AppColors.textMuted)),
          Text(stockLabel(p), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
          if (p.lowStockMilli > 0) Text('${context.t('min')}: ${Qty.format(p.lowStockMilli)} ${p.baseUnit}', style: const TextStyle(color: AppColors.textMuted)),
        ]),
      ),
      const SizedBox(height: 10),
      StreamBuilder<List<UnitOption>>(
        stream: repo.watchUnits(p.id),
        builder: (context, snap) {
          final units = snap.data ?? const <UnitOption>[];
          return Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.t('units_prices'), style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              for (final u in units)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Expanded(
                      child: Text('${u.name}${u.factorMilli == 1000 ? '' : '  (= ${Qty.format(u.factorMilli)} ${p.baseUnit})'}', style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    Text('${context.t('sell')} ${Money.format(u.salePricePaise, trimZeros: true)}  •  ${context.t('cost')} ${Money.format(u.costPricePaise, trimZeros: true)}', style: const TextStyle(fontSize: 13)),
                  ]),
                ),
              if (p.gstBps > 0) LabelValue('GST', '${(p.gstBps / 100).toStringAsFixed(p.gstBps % 100 == 0 ? 0 : 1)}%'),
              if (p.barcode != null) LabelValue(context.t('barcode'), p.barcode!),
              if (p.aliases.isNotEmpty) LabelValue(context.t('voice_names'), p.aliases),
            ]),
          );
        },
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: OutlinedButton.icon(onPressed: () => context.push('/txn/purchase'), icon: const Icon(Icons.add), label: Text(context.t('txn_purchase')))),
        const SizedBox(width: 8),
        Expanded(child: OutlinedButton.icon(onPressed: () => context.push('/txn/adjustIn'), icon: const Icon(Icons.tune), label: Text(context.t('adjust')))),
      ]),
    ]);
  }
}

class _Batches extends ConsumerWidget {
  const _Batches({required this.productId});
  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(productRepositoryProvider);
    final today = Fmt.startOfDay(DateTime.now());
    return StreamBuilder<List<BatchRow>>(
      stream: repo.watchBatches(productId),
      builder: (context, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final rows = snap.data!;
        if (rows.isEmpty) return EmptyState(icon: Icons.layers_outlined, message: context.t('no_batches'));
        return ListView.separated(
          itemCount: rows.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final b = rows[i];
            final expired = b.isExpiredAt(today);
            return ListTile(
              tileColor: Colors.white,
              title: Text('${context.t('batch_no')}: ${b.batchNo}', style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text([
                '${context.t('received')}: ${Fmt.date(b.receivedAt)}',
                'Qty received: ${Qty.format(b.qtyReceivedMilli)} ${b.baseUnit}',
                if (b.supplierName != null) 'Supplier: ${b.supplierName}',
                if (b.purchaseInvoice != null) 'Bill: ${b.purchaseInvoice}',
                'Lot cost: ${Money.format(b.costTotalPaise, trimZeros: true)}',
              ].join('  •  ')),
              trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('${Qty.format(b.balanceMilli)} ${b.baseUnit}', style: TextStyle(fontWeight: FontWeight.w800, color: b.balanceMilli > 0 ? AppColors.text : AppColors.textMuted)),
                if (b.expiry != null) Pill(Fmt.date(b.expiry!), color: expired ? AppColors.error : AppColors.textMuted),
              ]),
            );
          },
        );
      },
    );
  }
}
