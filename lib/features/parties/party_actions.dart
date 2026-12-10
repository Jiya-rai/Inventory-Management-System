import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/transaction_engine.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/ids.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../txn/pickers.dart';

/// Record money received from a customer / paid to a supplier (outside of a bill).
Future<bool> recordPaymentFlow(BuildContext context, WidgetRef ref, PartyKind kind, {PartyRow? party}) async {
  final p = party ?? await pickParty(context, kind);
  if (p == null || !context.mounted) return false;
  final amount = TextEditingController();
  final note = TextEditingController();
  var mode = PayMode.cash;
  final isCustomer = kind == PartyKind.customer;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text('${ctx.t(isCustomer ? 'money_received_from' : 'money_paid_to')} ${p.name}'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (p.balancePaise != 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  '${p.balancePaise < 0 ? (isCustomer ? 'Customer credit' : 'Advance with supplier') : ctx.t(isCustomer ? 'due_from' : 'due_to')}: ${Money.format(p.balancePaise.abs())}',
                  style: TextStyle(fontWeight: FontWeight.w700, color: p.balancePaise < 0 ? AppColors.blue : AppColors.warning),
                ),
              ),
            TextField(
              controller: amount,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: fieldDecoration(ctx.t('amount'), prefixText: '₹ '),
            ),
            if (p.balancePaise > 0)
              TextButton(onPressed: () => amount.text = Money.format(p.balancePaise, symbol: false).replaceAll(',', ''), child: Text(ctx.t('full_amount'))),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              for (final m in PayMode.values)
                ChoiceChip(label: Text(ctx.t(m.labelKey)), selected: mode == m, onSelected: (_) => setS(() => mode = m)),
            ]),
            const SizedBox(height: 8),
            TextField(controller: note, decoration: fieldDecoration(ctx.t('note'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.t('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.t('save'))),
        ],
      ),
    ),
  );
  final paise = Money.parse(amount.text);
  final noteText = note.text.trim();
  amount.dispose();
  note.dispose();
  if (ok != true) return false;
  if (paise == null || paise <= 0) {
    if (context.mounted) toast(context, context.t('err_amount'), error: true);
    return false;
  }
  try {
    await ref.read(transactionEngineProvider).postPayment(
          uuid: newId(),
          kind: kind,
          partyId: p.id,
          mode: mode,
          amountPaise: paise,
          note: noteText.isEmpty ? null : noteText,
        );
    if (context.mounted) toast(context, context.t('saved'));
    return true;
  } on EngineException catch (e) {
    if (context.mounted) toast(context, e.message, error: true);
  } catch (e) {
    if (context.mounted) toast(context, friendlyError(e), error: true);
  }
  return false;
}
