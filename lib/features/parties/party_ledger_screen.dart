import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../voice/nlp/assistant_action.dart';
import 'parties_screen.dart';
import 'party_actions.dart';

class PartyLedgerScreen extends ConsumerWidget {
  const PartyLedgerScreen({super.key, required this.kind, required this.partyId});
  final PartyKind kind;
  final String partyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(partyRepositoryProvider);
    final isCustomer = kind == PartyKind.customer;
    return StreamBuilder<PartyRow?>(
      stream: repo.watchOne(kind, partyId),
      builder: (context, snap) {
        if (snap.hasError) return Scaffold(appBar: AppBar(), body: Center(child: Text('Could not load account: ${snap.error}')));
        final p = snap.data;
        if (p == null) return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
        final settled = p.balancePaise == 0;
        final advance = p.balancePaise < 0;
        final title = settled
            ? 'Account settled'
            : advance
                ? (isCustomer ? 'Customer credit / advance' : 'Advance paid to supplier')
                : (isCustomer ? 'Outstanding from customer' : 'Payable to supplier');
        final color = settled
            ? AppColors.emerald
            : advance
                ? AppColors.blue
                : (isCustomer ? AppColors.warning : AppColors.error);
        final initials = p.name.trim().isEmpty ? '?' : p.name.trim().substring(0, 1).toUpperCase();
        return Scaffold(
          appBar: AppBar(
            title: const Text('Account details'),
            actions: [
              if (!isCustomer) ...[
                IconButton(
                  tooltip: 'Supplier purchase history',
                  icon: const Icon(Icons.history_rounded),
                  onPressed: () => context.push('/voice/answer', extra: AssistantAction(
                    type: AssistantActionType.supplierPurchaseHistory,
                    transcript: 'Open purchase history for ${p.name}',
                    partyId: p.id,
                    partyName: p.name,
                    partyKind: PartyKind.supplier,
                  )),
                ),
                IconButton(tooltip: 'Supplier-wise remaining stock', icon: const Icon(Icons.inventory_2_outlined), onPressed: () => context.push('/supplier/$partyId/stock')),
              ],
              IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => showPartyForm(context, ref, kind, existing: p)),
            ],
          ),
          body: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
              child: Panel(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Container(width: 48, height: 48, alignment: Alignment.center, decoration: BoxDecoration(color: AppColors.blueBg, borderRadius: BorderRadius.circular(16)), child: Text(initials, style: const TextStyle(color: AppColors.blue, fontSize: 19, fontWeight: FontWeight.w900))),
                    const SizedBox(width: 11),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.navy)),
                      if (p.phone != null && p.phone!.isNotEmpty) Text(p.phone!, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                    ])),
                    Pill(
                      settled ? 'SETTLED' : (isCustomer ? 'CUSTOMER' : 'SUPPLIER'),
                      color: settled ? AppColors.emerald : AppColors.blue,
                      bg: settled ? AppColors.successBg : AppColors.blueBg,
                    ),
                  ]),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(color: color.withAlpha(16), borderRadius: BorderRadius.circular(14)),
                    child: Row(children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title, style: const TextStyle(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        MoneyText(p.balancePaise.abs(), size: 25, color: color),
                      ])),
                      if (!settled)
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: isCustomer ? AppColors.emerald : AppColors.blue, minimumSize: const Size(100, 46)),
                          onPressed: () => recordPaymentFlow(context, ref, kind, party: p),
                          icon: const Icon(Icons.payments_outlined, size: 18),
                          label: Text(isCustomer ? 'Receive' : 'Pay'),
                        ),
                    ]),
                  ),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: Row(children: [
                const Expanded(child: Text('Transaction history', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: AppColors.navy))),
                Text('Latest first', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
              ]),
            ),
            Expanded(
              child: StreamBuilder<List<PartyEntry>>(
                stream: repo.watchLedger(kind, partyId),
                builder: (context, s) {
                  if (s.hasError) return Center(child: Text('Could not load ledger: ${s.error}'));
                  if (!s.hasData) return const Center(child: CircularProgressIndicator());
                  final rows = s.data!.reversed.toList();
                  if (rows.isEmpty) return const EmptyState(icon: Icons.receipt_long_rounded, message: 'No transactions recorded for this account yet.');
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 7),
                    itemBuilder: (_, i) {
                      final e = rows[i];
                      final up = e.deltaPaise > 0;
                      final movementColor = up ? AppColors.warning : AppColors.emerald;
                      return Panel(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                        child: Row(children: [
                          IconBadge(icon: e.isPayment ? Icons.currency_rupee_rounded : Icons.receipt_long_rounded, color: e.isPayment ? AppColors.emerald : AppColors.blue, background: e.isPayment ? AppColors.successBg : AppColors.blueBg, size: 38),
                          const SizedBox(width: 10),
                          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(e.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 3),
                            Text('${e.ref.isEmpty ? '' : '${e.ref}  •  '}${Fmt.dateTime(e.at)}', style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
                          ])),
                          const SizedBox(width: 8),
                          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text('${up ? '+' : '-'}${Money.format(e.deltaPaise.abs())}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: movementColor)),
                            const SizedBox(height: 3),
                            Text('Balance ${Money.format(e.balanceAfter, trimZeros: true)}', style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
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
      },
    );
  }
}
