import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/transaction_engine.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/ids.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../voice/nlp/assistant_action.dart';
import '../txn/pickers.dart';

/// An explicit edit-and-confirm step for voice payment commands.
class VoicePaymentScreen extends ConsumerStatefulWidget {
  const VoicePaymentScreen({super.key, required this.action});
  final AssistantAction action;

  @override
  ConsumerState<VoicePaymentScreen> createState() => _VoicePaymentScreenState();
}

class _VoicePaymentScreenState extends ConsumerState<VoicePaymentScreen> {
  late final TextEditingController _amount = TextEditingController(
    text: widget.action.amountPaise == null
        ? ''
        : Money.format(widget.action.amountPaise!, symbol: false, trimZeros: true).replaceAll(',', ''),
  );
  late final TextEditingController _note = TextEditingController(text: 'Voice: ${widget.action.transcript}');
  PartyKind? _kind;
  late PayMode _mode = widget.action.payMode ?? PayMode.cash;
  PartyRow? _party;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _kind = widget.action.partyKind;
    _loadParty();
  }

  Future<void> _loadParty() async {
    if (widget.action.partyId != null && _kind != null) {
      final p = await ref.read(partyRepositoryProvider).get(_kind!, widget.action.partyId!);
      if (mounted) setState(() => _party = p);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _setKind(PartyKind kind) {
    if (_kind == kind) return;
    setState(() { _kind = kind; _party = null; _error = null; });
  }

  Future<void> _chooseParty() async {
    final kind = _kind;
    if (kind == null) {
      setState(() => _error = 'Choose customer or supplier first');
      return;
    }
    final p = await pickParty(context, kind);
    if (p != null && mounted) setState(() => _party = p);
  }

  Future<void> _confirm() async {
    final party = _party;
    final amount = Money.parse(_amount.text);
    final kind = _kind;
    if (kind == null) {
      setState(() => _error = 'Choose whether this is a customer or supplier payment');
      return;
    }
    if (party == null) {
      setState(() => _error = 'Select the correct ${kind.name} first');
      return;
    }
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Enter an amount greater than zero');
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      await ref.read(transactionEngineProvider).postPayment(
        uuid: newId(),
        kind: kind,
        partyId: party.id,
        mode: _mode,
        amountPaise: amount,
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      );
      if (!mounted) return;
      toast(context, 'Payment saved');
      context.pop();
    } on EngineException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final supplier = _kind == PartyKind.supplier;
    return Scaffold(
      appBar: AppBar(title: const Text('Review voice payment')),
      body: _loading ? const Center(child: CircularProgressIndicator()) : ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          Panel(color: AppColors.blueBg, borderColor: AppColors.blue.withAlpha(45), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Heard command', style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.navy)),
            const SizedBox(height: 5),
            Text('“${widget.action.transcript}”', style: const TextStyle(color: AppColors.textMuted)),
            const SizedBox(height: 7),
            const Text('Nothing is saved until you tap Confirm payment.', style: TextStyle(color: AppColors.blue, fontSize: 11, fontWeight: FontWeight.w700)),
          ])),
          const SizedBox(height: 12),
          Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Account type', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 7),
            Wrap(spacing: 8, children: [
              ChoiceChip(label: const Text('Customer'), selected: _kind == PartyKind.customer, onSelected: (_) => _setKind(PartyKind.customer)),
              ChoiceChip(label: const Text('Supplier'), selected: _kind == PartyKind.supplier, onSelected: (_) => _setKind(PartyKind.supplier)),
            ]),
          ])),
          const SizedBox(height: 10),
          Panel(onTap: _chooseParty, child: Row(children: [
            Icon(supplier ? Icons.local_shipping_outlined : Icons.person_outline, color: AppColors.blue),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_kind == null ? 'Choose account type first' : (supplier ? 'Pay supplier' : 'Receive from customer'), style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
              Text(_party?.name ?? 'Choose ${_kind?.name ?? 'party'}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              if (_party != null) Text('Current balance: ${Money.format(_party!.balancePaise.abs())}', style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
            ])),
            const Icon(Icons.edit_outlined),
          ])),
          const SizedBox(height: 10),
          Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Amount', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 7),
            TextField(controller: _amount, autofocus: widget.action.amountPaise == null, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: fieldDecoration('Payment amount', prefixText: '₹ ')),
            const SizedBox(height: 12),
            const Text('Payment method', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 7),
            Wrap(spacing: 7, children: [for (final m in PayMode.values) ChoiceChip(label: Text(m.name.toUpperCase()), selected: _mode == m, onSelected: (_) => setState(() => _mode = m))]),
            const SizedBox(height: 10),
            TextField(controller: _note, maxLines: 2, decoration: fieldDecoration('Note / reference')),
          ])),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w700))),
          const SizedBox(height: 14),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.emerald, minimumSize: const Size(double.infinity, 56)),
            onPressed: _saving ? null : _confirm,
            icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.verified_rounded),
            label: Text(_saving ? 'Saving…' : 'Confirm payment'),
          ),
          const SizedBox(height: 6),
          const Text('Check party, amount and method carefully. This creates an immutable ledger entry.', textAlign: TextAlign.center, style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
        ],
      ),
    );
  }
}
