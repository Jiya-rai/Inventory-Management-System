import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/utils/qty.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';

class StockLedgerScreen extends StatelessWidget {
  const StockLedgerScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.t('stock_ledger'))),
        body: const LedgerList(),
      );
}

/// Every stock movement (nothing is ever edited or deleted - corrections are new entries).
class LedgerList extends ConsumerWidget {
  const LedgerList({super.key, this.productId});
  final String? productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(productRepositoryProvider);
    return StreamBuilder<List<LedgerRow>>(
      stream: repo.watchLedger(productId: productId),
      builder: (context, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final rows = snap.data!;
        if (rows.isEmpty) return EmptyState(icon: Icons.history, message: context.t('no_movements'));
        return ListView.separated(
          itemCount: rows.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final r = rows[i];
            final inward = r.qtyBaseMilli > 0;
            final type = TxnType.values.where((t) => t.code == r.movementType).firstOrNull;
            final movementLabel = type?.labelKey != null
                ? context.t(type!.labelKey)
                : switch (r.movementType) {
                    'TRANSFER_IN' => 'Transfer in',
                    'TRANSFER_OUT' => 'Transfer out',
                    _ => r.movementType.replaceAll('_', ' ').toLowerCase(),
                  };
            return ListTile(
              tileColor: Colors.white,
              title: Text(productId == null ? r.productName : movementLabel, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text([
                if (productId == null) movementLabel,
                if (r.invoiceNo != null) r.invoiceNo!,
                if (r.batchNo != null) '${context.t('batch_no')}: ${r.batchNo}',
                if (r.note == 'NEGATIVE_STOCK') context.t('negative_stock') else if (r.note?.isNotEmpty == true) r.note!,
                Fmt.dateTime(r.createdAt),
              ].join(' • ')),
              trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('${inward ? '+' : ''}${Qty.format(r.qtyBaseMilli)} ${r.baseUnit}',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: inward ? AppColors.emerald : AppColors.error)),
                if (r.valuePaise != 0) Text(Money.format(r.valuePaise.abs(), trimZeros: true), style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
              ]),
            );
          },
        );
      },
    );
  }
}
