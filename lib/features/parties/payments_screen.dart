import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import 'party_actions.dart';

class PaymentsScreen extends ConsumerWidget {
  const PaymentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(partyRepositoryProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Payments')),
      body: Column(children: [
        const PageHeading(title: 'Money movement', subtitle: 'Record collections and supplier payouts'),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 13),
          child: Row(children: [
            Expanded(
              child: _PaymentAction(
                icon: Icons.south_west_rounded,
                title: 'Receive money',
                subtitle: 'Customer payment',
                color: AppColors.emerald,
                background: AppColors.successBg,
                onTap: () => recordPaymentFlow(context, ref, PartyKind.customer),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: _PaymentAction(
                icon: Icons.north_east_rounded,
                title: 'Pay supplier',
                subtitle: 'Outgoing payment',
                color: AppColors.blue,
                background: AppColors.blueBg,
                onTap: () => recordPaymentFlow(context, ref, PartyKind.supplier),
              ),
            ),
          ]),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 9),
          child: Row(children: [
            Expanded(child: Text('Recent transactions', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: AppColors.navy))),
            Text('Latest first', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
          ]),
        ),
        Expanded(
          child: StreamBuilder<List<PaymentRow>>(
            stream: repo.watchPayments(),
            builder: (context, snap) {
              if (snap.hasError) return Center(child: Text('Could not load payments: ${snap.error}', style: const TextStyle(color: AppColors.error)));
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final rows = snap.data!;
              if (rows.isEmpty) return const EmptyState(icon: Icons.payments_outlined, message: 'No payments recorded yet. Receive or pay a transaction to get started.');
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
                itemCount: rows.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final r = rows[i];
                  final isIn = r.direction == 'IN';
                  final color = isIn ? AppColors.emerald : AppColors.error;
                  return Panel(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    child: Row(children: [
                      IconBadge(icon: isIn ? Icons.south_west_rounded : Icons.north_east_rounded, color: color, background: color.withAlpha(18), size: 42),
                      const SizedBox(width: 11),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.partyName ?? 'Walk-in customer', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: AppColors.navy)),
                        const SizedBox(height: 3),
                        Text([
                          context.t(PayMode.fromCode(r.mode).labelKey),
                          if (r.invoiceNo != null) r.invoiceNo!,
                          Fmt.dateTime(r.createdAt),
                        ].join('  •  '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
                      ])),
                      const SizedBox(width: 8),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text('${isIn ? '+' : '-'}${Money.format(r.amountPaise, trimZeros: true)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: color)),
                        const SizedBox(height: 4),
                        Pill(isIn ? 'MONEY IN' : 'MONEY OUT', color: color, bg: color.withAlpha(18)),
                      ]),
                    ]),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}

class _PaymentAction extends StatelessWidget {
  const _PaymentAction({required this.icon, required this.title, required this.subtitle, required this.color, required this.background, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final Color background;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Panel(
        onTap: onTap,
        color: background,
        borderColor: color.withAlpha(55),
        padding: const EdgeInsets.all(13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 12),
          Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: color)),
          const SizedBox(height: 3),
          Text(subtitle, style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
        ]),
      );
}
