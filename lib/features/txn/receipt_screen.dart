import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/utils/qty.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../data/repositories/report_repository.dart';
import '../../domain/enums.dart';

final txnDetailProvider = FutureProvider.autoDispose.family<TxnDetail?, String>(
    (ref, id) => ref.watch(reportRepositoryProvider).detail(id));

class ReceiptScreen extends ConsumerWidget {
  const ReceiptScreen({super.key, required this.txnId});
  final String txnId;

  Future<void> _print(BuildContext context, WidgetRef ref, TxnDetail d, {required bool share}) async {
    try {
      final shop = await ref.read(settingsRepositoryProvider).load();
      final bytes = await ref.read(invoiceServiceProvider).build(d, shop);
      final name = '${d.txn.invoiceNo}.pdf';
      if (share) {
        await Printing.sharePdf(bytes: bytes, filename: name);
      } else {
        await Printing.layoutPdf(onLayout: (_) async => bytes, name: name);
      }
    } catch (e) {
      if (context.mounted) toast(context, friendlyError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(txnDetailProvider(txnId));
    return Scaffold(
      appBar: AppBar(title: Text(context.t('receipt'))),
      body: AsyncBody<TxnDetail?>(
        value: async,
        builder: (d) {
          if (d == null) return EmptyState(icon: Icons.receipt_long, message: context.t('not_found'));
          final t = d.txn;
          final type = TxnType.fromCode(t.type);
          return Column(children: [
            Expanded(
              child: ListView(padding: const EdgeInsets.all(14), children: [
                Panel(
                  color: AppColors.successBg,
                  borderColor: AppColors.emerald,
                  child: Row(children: [
                    const Icon(Icons.check_circle, color: AppColors.emerald, size: 34),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(context.t('saved'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: AppColors.emerald)),
                        Text('${t.invoiceNo}  •  ${Fmt.dateTime(t.createdAt)}', style: const TextStyle(color: AppColors.textMuted)),
                      ]),
                    ),
                    if (t.source == 'VOICE') Pill(context.t('voice')),
                  ]),
                ),
                const SizedBox(height: 12),
                Panel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(context.t(type.labelKey), style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (d.partyName != null) Text(d.partyName!, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const Divider(),
                    for (final i in d.items)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(i.productName, style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text('${Qty.format(i.qtyMilli)} ${i.unitName} × ${Money.format(i.ratePaise, trimZeros: true)}',
                                  style: const TextStyle(color: AppColors.textMuted)),
                            ]),
                          ),
                          MoneyText(i.grossPaise, size: 15),
                        ]),
                      ),
                    const Divider(),
                    LabelValue(context.t('subtotal'), Money.format(t.subtotalPaise)),
                    if (t.discountPaise > 0) LabelValue(context.t('discount'), '- ${Money.format(t.discountPaise)}'),
                    if (t.taxPaise > 0) LabelValue(context.t('gst'), Money.format(t.taxPaise)),
                    LabelValue(context.t('total'), Money.format(t.totalPaise), bold: true),
                    if (type.isMoney) ...[
                      for (final p in d.payments) LabelValue(context.t(PayMode.fromCode(p.mode).labelKey), Money.format(p.amountPaise)),
                      if (d.balancePaise > 0) LabelValue(context.t('balance_udhar'), Money.format(d.balancePaise), bold: true),
                    ],
                  ]),
                ),
              ]),
            ),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: AppColors.border))),
              child: SafeArea(
                top: false,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    Expanded(child: FilledButton.icon(onPressed: () => _print(context, ref, d, share: false), icon: const Icon(Icons.print), label: Text(context.t('print')))),
                    const SizedBox(width: 10),
                    Expanded(child: OutlinedButton.icon(onPressed: () => _print(context, ref, d, share: true), icon: const Icon(Icons.share), label: Text(context.t('share')))),
                  ]),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
                      child: Text(context.t('done')),
                    ),
                  ),
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }
}
