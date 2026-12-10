import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../data/repositories/product_repository.dart' show ValidationError;
import '../../domain/enums.dart';
import '../../domain/models.dart';

/// Add or edit a customer / supplier. Returns true when saved.
Future<bool> showPartyForm(BuildContext context, WidgetRef ref, PartyKind kind, {PartyRow? existing, String? initialName}) async {
  final name = TextEditingController(text: existing?.name ?? initialName ?? '');
  final phone = TextEditingController(text: existing?.phone ?? '');
  final address = TextEditingController(text: existing?.address ?? '');
  final gstin = TextEditingController(text: existing?.gstin ?? '');
  final aliases = TextEditingController(text: existing?.aliases ?? '');
  String? error;
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ctx.t(kind == PartyKind.customer ? (existing == null ? 'add_customer' : 'edit_customer') : (existing == null ? 'add_supplier' : 'edit_supplier')),
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              TextField(controller: name, autofocus: true, textCapitalization: TextCapitalization.words, decoration: fieldDecoration(ctx.t('name'))),
              const SizedBox(height: 10),
              TextField(controller: phone, keyboardType: TextInputType.phone, decoration: fieldDecoration(ctx.t('phone'))),
              const SizedBox(height: 10),
              TextField(controller: address, decoration: fieldDecoration(ctx.t('address'))),
              const SizedBox(height: 10),
              TextField(controller: gstin, textCapitalization: TextCapitalization.characters, decoration: fieldDecoration('GSTIN')),
              const SizedBox(height: 10),
              TextField(controller: aliases, decoration: fieldDecoration(ctx.t('voice_names'), hint: 'Ramesh, रमेश')),
              if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w700))),
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.emerald, minimumSize: const Size(double.infinity, 54)),
                onPressed: () async {
                  try {
                    await ref.read(partyRepositoryProvider).save(PartyInput(
                          id: existing?.id,
                          kind: kind,
                          name: name.text,
                          phone: phone.text,
                          address: address.text,
                          gstin: gstin.text.trim().toUpperCase(),
                          aliases: aliases.text,
                        ));
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  } on ValidationError catch (e) {
                    setS(() => error = e.message);
                  }
                },
                child: Text(ctx.t('save')),
              ),
            ]),
          ),
        ),
      ),
    ),
  );
  for (final c in [name, phone, address, gstin, aliases]) {
    c.dispose();
  }
  return saved ?? false;
}

class PartiesScreen extends ConsumerStatefulWidget {
  const PartiesScreen({super.key, required this.kind, this.initialName});
  final PartyKind kind;
  final String? initialName;

  @override
  ConsumerState<PartiesScreen> createState() => _PartiesScreenState();
}

class _PartiesScreenState extends ConsumerState<PartiesScreen> {
  bool _openedInitialForm = false;
  final TextEditingController _q = TextEditingController();
  bool _onlyBalance = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_openedInitialForm && widget.initialName != null) {
      _openedInitialForm = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showPartyForm(context, ref, widget.kind, initialName: widget.initialName);
      });
    }
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isCustomer = widget.kind == PartyKind.customer;
    final repo = ref.watch(partyRepositoryProvider);
    final title = isCustomer ? 'Customers' : 'Suppliers';
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            tooltip: isCustomer ? 'Add customer' : 'Add supplier',
            onPressed: () => showPartyForm(context, ref, widget.kind),
            icon: const Icon(Icons.person_add_alt_1_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 9),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              isCustomer ? 'Customer accounts and outstanding balances' : 'Supplier accounts, purchases and payable balances',
              style: const TextStyle(fontSize: 11, color: AppColors.textMuted, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
          child: TextField(
            controller: _q,
            decoration: fieldDecoration(isCustomer ? 'Search customers' : 'Search suppliers', hint: 'Name or mobile number', suffixIcon: const Icon(Icons.search_rounded)),
            onChanged: (_) => setState(() {}),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Row(children: [
            ChoiceChip(label: const Text('All accounts'), selected: !_onlyBalance, onSelected: (_) => setState(() => _onlyBalance = false)),
            const SizedBox(width: 8),
            ChoiceChip(label: const Text('With balance'), selected: _onlyBalance, onSelected: (_) => setState(() => _onlyBalance = true)),
          ]),
        ),
        Expanded(
          child: StreamBuilder<List<PartyRow>>(
            stream: repo.watch(widget.kind, query: _q.text),
            builder: (context, snap) {
              if (snap.hasError) return Center(child: Text('Could not load accounts: ${snap.error}', style: const TextStyle(color: AppColors.error)));
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final rows = snap.data!.where((p) => !_onlyBalance || p.balancePaise != 0).toList();
              if (rows.isEmpty) {
                return EmptyState(
                  icon: Icons.people_outline_rounded,
                  message: _onlyBalance ? 'No accounts with an outstanding balance.' : context.t('no_parties'),
                  action: !_onlyBalance ? FilledButton.icon(onPressed: () => showPartyForm(context, ref, widget.kind), icon: const Icon(Icons.add), label: Text(isCustomer ? 'Add customer' : 'Add supplier')) : null,
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 112),
                itemCount: rows.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final p = rows[i];
                  final balance = p.balancePaise.abs();
                  final settled = p.balancePaise == 0;
                  final advance = p.balancePaise < 0;
                  final color = settled
                      ? AppColors.emerald
                      : advance
                          ? AppColors.blue
                          : (isCustomer ? AppColors.warning : AppColors.error);
                  final initials = p.name.trim().isEmpty ? '?' : p.name.trim().substring(0, 1).toUpperCase();
                  return Panel(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    onTap: () => context.push('/party/${widget.kind.name}/${p.id}'),
                    child: Row(children: [
                      Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: isCustomer ? AppColors.blueBg : AppColors.violetBg, borderRadius: BorderRadius.circular(15)),
                        child: Text(initials, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: isCustomer ? AppColors.blue : AppColors.violet)),
                      ),
                      const SizedBox(width: 11),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.navy)),
                        const SizedBox(height: 3),
                        Text(p.phone?.isNotEmpty == true ? p.phone! : 'No mobile number', style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                      ])),
                      const SizedBox(width: 8),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(settled ? 'Settled' : Money.format(balance, trimZeros: true), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: color)),
                        const SizedBox(height: 4),
                        Pill(
                          settled
                              ? 'CLEAR'
                              : advance
                                  ? (isCustomer ? 'CUSTOMER CREDIT' : 'ADVANCE PAID')
                                  : (isCustomer ? 'TO RECEIVE' : 'TO PAY'),
                          color: color,
                          bg: color.withAlpha(18),
                        ),
                      ]),
                      const SizedBox(width: 2),
                      const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted, size: 18),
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
