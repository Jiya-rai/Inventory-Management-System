import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/utils/qty.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';

/// Search-and-pick a product. Returns the chosen row.
Future<ProductRow?> pickProduct(BuildContext context, {String initialQuery = ''}) {
  return showModalBottomSheet<ProductRow>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.background,
    builder: (_) => _ProductPicker(initialQuery: initialQuery),
  );
}

class _ProductPicker extends ConsumerStatefulWidget {
  const _ProductPicker({required this.initialQuery});
  final String initialQuery;

  @override
  ConsumerState<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends ConsumerState<_ProductPicker> {
  late final TextEditingController _c = TextEditingController(text: widget.initialQuery);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(productRepositoryProvider);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.8,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                controller: _c,
                autofocus: true,
                decoration: fieldDecoration(context.t('search_product'), suffixIcon: const Icon(Icons.search)),
                onChanged: (_) => setState(() {}),
              ),
            ),
            Expanded(
              child: StreamBuilder<List<ProductRow>>(
                stream: repo.watchList(query: _c.text, limit: 40),
                builder: (context, snap) {
                  final rows = snap.data ?? const <ProductRow>[];
                  if (rows.isEmpty) {
                    return EmptyState(icon: Icons.inventory_2_outlined, message: context.t('no_products'));
                  }
                  return ListView.separated(
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final p = rows[i];
                      return ListTile(
                        tileColor: Colors.white,
                        title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('${context.t('stock')}: ${Qty.format(p.stockMilli)} ${p.baseUnit}'),
                        trailing: p.defaultUnit == null ? null : Text('${Money.format(p.defaultUnit!.salePricePaise, trimZeros: true)} / ${p.defaultUnit!.name}'),
                        onTap: () => Navigator.pop(context, p),
                      );
                    },
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Search-and-pick a customer or supplier, with quick add.
Future<PartyRow?> pickParty(BuildContext context, PartyKind kind) {
  return showModalBottomSheet<PartyRow>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.background,
    builder: (_) => _PartyPicker(kind: kind),
  );
}

class _PartyPicker extends ConsumerStatefulWidget {
  const _PartyPicker({required this.kind});
  final PartyKind kind;

  @override
  ConsumerState<_PartyPicker> createState() => _PartyPickerState();
}

class _PartyPickerState extends ConsumerState<_PartyPicker> {
  final TextEditingController _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(partyRepositoryProvider);
    final isCustomer = widget.kind == PartyKind.customer;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.75,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _c,
                    autofocus: true,
                    decoration: fieldDecoration(context.t(isCustomer ? 'search_customer' : 'search_supplier'),
                        suffixIcon: const Icon(Icons.search)),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: context.t('add_new'),
                  onPressed: () async {
                    final p = await showQuickAddParty(context, ref, widget.kind, initialName: _c.text);
                    if (p != null && context.mounted) Navigator.pop(context, p);
                  },
                  icon: const Icon(Icons.person_add_alt_1),
                ),
              ]),
            ),
            Expanded(
              child: StreamBuilder<List<PartyRow>>(
                stream: repo.watch(widget.kind, query: _c.text),
                builder: (context, snap) {
                  final rows = snap.data ?? const <PartyRow>[];
                  if (rows.isEmpty) {
                    return EmptyState(icon: Icons.people_outline, message: context.t('no_parties'));
                  }
                  return ListView.separated(
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final p = rows[i];
                      return ListTile(
                        tileColor: Colors.white,
                        title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: p.phone == null ? null : Text(p.phone!),
                        trailing: p.balancePaise == 0 ? null : MoneyText(p.balancePaise, size: 14, color: AppColors.warning),
                        onTap: () => Navigator.pop(context, p),
                      );
                    },
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Small dialog: name + phone. Returns the saved party.
Future<PartyRow?> showQuickAddParty(BuildContext context, WidgetRef ref, PartyKind kind, {String initialName = ''}) async {
  final name = TextEditingController(text: initialName);
  final phone = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(ctx.t(kind == PartyKind.customer ? 'add_customer' : 'add_supplier')),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, autofocus: true, textCapitalization: TextCapitalization.words, decoration: fieldDecoration(ctx.t('name'))),
        const SizedBox(height: 12),
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: fieldDecoration(ctx.t('phone'))),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.t('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.t('save'))),
      ],
    ),
  );
  if (ok != true || name.text.trim().isEmpty) return null;
  final repo = ref.read(partyRepositoryProvider);
  final id = await repo.save(PartyInput(kind: kind, name: name.text, phone: phone.text));
  return repo.get(kind, id);
}
