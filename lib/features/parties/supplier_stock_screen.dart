import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/utils/qty.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../domain/models.dart';

/// Supplier-to-product stock provenance: only quantity left in purchase lots
/// originating from this supplier is shown here.
class SupplierStockScreen extends ConsumerWidget {
  const SupplierStockScreen({super.key, required this.supplierId});
  final String supplierId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(productRepositoryProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Supplier stock & lots')),
      body: StreamBuilder<List<BatchRow>>(
        stream: repo.watchSupplierBatches(supplierId),
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Could not load supplier lots: ${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final lots = snap.data!;
          if (lots.isEmpty) return const EmptyState(icon: Icons.inventory_2_outlined, message: 'No remaining stock from this supplier. Purchase history is still available in the account ledger.');
          final groups = <String, List<BatchRow>>{};
          for (final lot in lots) {
            (groups[lot.productId] ??= []).add(lot);
          }
          final totalValue = lots.fold<int>(0, (sum, lot) => sum + (lot.unitCostPaise * lot.balanceMilli ~/ 1000));
          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
            children: [
              Panel(
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Remaining stock value', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                    const SizedBox(height: 4),
                    MoneyText(totalValue, size: 22),
                    const SizedBox(height: 3),
                    Text('${groups.length} products  •  ${lots.length} open lots', style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                  ])),
                  IconBadge(icon: Icons.warehouse_outlined, color: AppColors.blue, background: AppColors.blueBg, size: 48),
                ]),
              ),
              const SizedBox(height: 10),
              for (final entry in groups.entries) ...[
                Builder(builder: (context) {
                  final rows = entry.value;
                  final first = rows.first;
                  final remaining = rows.fold<int>(0, (sum, lot) => sum + lot.balanceMilli);
                  return Panel(
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(first.productName, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: AppColors.navy))),
                        Text('${Qty.format(remaining)} ${first.baseUnit}', style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.emerald)),
                      ]),
                      const SizedBox(height: 8),
                      for (final lot in rows) Padding(
                        padding: const EdgeInsets.only(top: 7),
                        child: Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(10)),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Expanded(child: Text('Lot ${lot.batchNo}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12))),
                              Text('${Qty.format(lot.balanceMilli)} ${lot.baseUnit}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                            ]),
                            const SizedBox(height: 3),
                            Text([
                              if (lot.purchaseInvoice != null) lot.purchaseInvoice!,
                              'Qty received ${Qty.format(lot.qtyReceivedMilli)} ${lot.baseUnit}',
                              'Received ${Fmt.date(lot.receivedAt)}',
                              'Cost ${Money.format(lot.unitCostPaise, trimZeros: true)}/${lot.baseUnit}',
                              if (lot.expiry != null) 'Expiry ${Fmt.date(lot.expiry!)}',
                            ].join('  •  '), style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
                          ]),
                        ),
                      ),
                      Align(alignment: Alignment.centerRight, child: TextButton.icon(
                        onPressed: () => context.push('/product/${first.productId}'),
                        icon: const Icon(Icons.open_in_new, size: 15),
                        label: const Text('Product details'),
                      )),
                    ]),
                  );
                }),
                const SizedBox(height: 9),
              ],
            ],
          );
        },
      ),
    );
  }
}
