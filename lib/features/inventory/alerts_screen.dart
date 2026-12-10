import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/qty.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../domain/models.dart';
import 'inventory_screen.dart' show stockLabel;

class AlertsScreen extends ConsumerWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(productRepositoryProvider);
    final today = Fmt.startOfDay(DateTime.now());
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.t('alerts')),
          bottom: TabBar(
            indicatorColor: AppColors.blue,
            labelColor: AppColors.blue,
            unselectedLabelColor: AppColors.textMuted,
            tabs: [Tab(text: context.t('tab_low')), Tab(text: context.t('tab_expiring')), Tab(text: context.t('tab_expired'))],
          ),
        ),
        body: TabBarView(children: [
          StreamBuilder<List<ProductRow>>(
            stream: repo.watchList(filter: StockFilter.low),
            builder: (context, snap) {
              final rows = snap.data ?? const <ProductRow>[];
              if (rows.isEmpty) return EmptyState(icon: Icons.check_circle_outline, message: context.t('nothing_low'));
              return ListView(children: [
                for (final p in rows)
                  ListTile(
                    tileColor: Colors.white,
                    title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text('${stockLabel(p)}   (${context.t('min')}: ${Qty.format(p.lowStockMilli)} ${p.baseUnit})'),
                    onTap: () => context.push('/product/${p.id}'),
                  ),
              ]);
            },
          ),
          StreamBuilder<List<BatchRow>>(
            stream: repo.watchExpiryAlerts(withinDays: 30),
            builder: (context, snap) {
              final rows = (snap.data ?? const <BatchRow>[]).where((b) => !b.isExpiredAt(today)).toList();
              if (rows.isEmpty) return EmptyState(icon: Icons.check_circle_outline, message: context.t('nothing_expiring'));
              return ListView(children: [for (final b in rows) _batchTile(context, b, false)]);
            },
          ),
          StreamBuilder<List<BatchRow>>(
            stream: repo.watchExpiryAlerts(withinDays: 30),
            builder: (context, snap) {
              final rows = (snap.data ?? const <BatchRow>[]).where((b) => b.isExpiredAt(today)).toList();
              if (rows.isEmpty) return EmptyState(icon: Icons.check_circle_outline, message: context.t('nothing_expired'));
              return Column(children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Panel(
                    color: AppColors.errorBg,
                    borderColor: AppColors.error,
                    child: Row(children: [
                      Expanded(child: Text(context.t('expired_help'), style: const TextStyle(fontWeight: FontWeight.w600))),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: AppColors.error, minimumSize: const Size(90, 44)),
                        onPressed: () => context.push('/txn/expired'),
                        child: Text(context.t('write_off')),
                      ),
                    ]),
                  ),
                ),
                Expanded(child: ListView(children: [for (final b in rows) _batchTile(context, b, true)])),
              ]);
            },
          ),
        ]),
      ),
    );
  }

  Widget _batchTile(BuildContext context, BatchRow b, bool expired) => ListTile(
        tileColor: Colors.white,
        title: Text(b.productName, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('${context.t('batch_no')}: ${b.batchNo}  •  ${Qty.format(b.balanceMilli)} ${b.baseUnit}'),
        trailing: Pill(Fmt.date(b.expiry!), color: expired ? AppColors.error : AppColors.warning),
        onTap: () => context.push('/product/${b.productId}'),
      );
}
