import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/common.dart';
import '../../domain/enums.dart';
import '../../data/repositories/expense_repository.dart';

class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key, this.initialAmountPaise, this.initialCategory, this.transcript});
  final int? initialAmountPaise;
  final String? initialCategory;
  final String? transcript;
  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  static const _categories = ['Rent', 'Salary', 'Electricity', 'Transport', 'Packaging', 'Maintenance', 'Food', 'Marketing', 'Other'];
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String _category = 'Other';
  PayMode _mode = PayMode.cash;
  late Future<List<ExpenseRow>> _history;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialAmountPaise != null && widget.initialAmountPaise! > 0) {
      _amount.text = Money.format(widget.initialAmountPaise!, symbol: false);
    }
    if (widget.transcript?.isNotEmpty == true) _note.text = widget.transcript!;
    if (widget.initialCategory != null && _categories.contains(widget.initialCategory)) _category = widget.initialCategory!;
    _history = ref.read(expenseRepositoryProvider).recent();
  }

  Future<void> _save() async {
    final amount = Money.parse(_amount.text);
    if (amount == null || amount <= 0) {
      toast(context, 'Enter a valid expense amount.', error: true);
      return;
    }
    final note = _note.text.trim();
    final ok = await confirmDialog(context, title: 'Confirm expense', message: 'Record ${Money.format(amount)} under $_category using ${_mode.name.toUpperCase()}? This will be included in net-profit reporting.');
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    try {
      await ref.read(expenseRepositoryProvider).add(category: _category, amountPaise: amount, mode: _mode.code, note: note.isEmpty ? null : note);
      if (!mounted) return;
      _amount.clear();
      _note.clear();
      setState(() => _history = ref.read(expenseRepositoryProvider).recent());
      toast(context, 'Expense recorded');
    } catch (e) {
      if (mounted) toast(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() { _amount.dispose(); _note.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Expenses')),
    body: ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 26), children: [
      if (widget.transcript?.isNotEmpty == true) Panel(color: AppColors.blueBg, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Voice request • review before saving', style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.navy)),
        const SizedBox(height: 5), Text('“${widget.transcript}”', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
      ])),
      Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('New expense', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.navy)),
        const SizedBox(height: 10),
        TextField(controller: _amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: fieldDecoration('Amount', prefixText: '₹ ')),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(initialValue: _category, isExpanded: true, decoration: fieldDecoration('Category'), items: [for (final c in _categories) DropdownMenuItem(value: c, child: Text(c))], onChanged: _saving ? null : (v) { if (v != null) setState(() => _category = v); }),
        const SizedBox(height: 10),
        DropdownButtonFormField<PayMode>(initialValue: _mode, decoration: fieldDecoration('Payment mode'), items: [for (final m in PayMode.values) DropdownMenuItem(value: m, child: Text(m.name.toUpperCase()))], onChanged: _saving ? null : (v) { if (v != null) setState(() => _mode = v); }),
        const SizedBox(height: 10),
        TextField(controller: _note, minLines: 1, maxLines: 3, decoration: fieldDecoration('Note / voice details')),
        const SizedBox(height: 13),
        SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _saving ? null : _save, icon: _saving ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check_circle_outline), label: Text(_saving ? 'Saving…' : 'Review & save expense'))),
      ])),
      const SizedBox(height: 12),
      const SectionTitle('Recent expenses', icon: Icons.receipt_long_outlined),
      FutureBuilder<List<ExpenseRow>>(
        future: _history,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator()));
          if (snap.hasError) return Text(friendlyError(snap.error ?? StateError('Expense history could not be loaded')));
          final rows = snap.data ?? const <ExpenseRow>[];
          final total = rows.fold<int>(0, (a, e) => a + e.amountPaise);
          if (rows.isEmpty) return const EmptyState(icon: Icons.receipt_long_outlined, message: 'No expenses recorded yet.');
          return Column(children: [
            Panel(child: Row(children: [const Expanded(child: Text('Total of latest 100 entries', style: TextStyle(color: AppColors.textMuted, fontSize: 11)),), MoneyText(total, size: 20, color: AppColors.warning)])),
            for (final row in rows) Panel(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9), child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(row.category, style: const TextStyle(fontWeight: FontWeight.w900)), if (row.note?.isNotEmpty == true) Text(row.note!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.textMuted, fontSize: 10)), Text('${row.createdAt.day.toString().padLeft(2, '0')}-${row.createdAt.month.toString().padLeft(2, '0')}-${row.createdAt.year} • ${row.mode}', style: const TextStyle(color: AppColors.textMuted, fontSize: 10))])),
              MoneyText(row.amountPaise, size: 15, color: AppColors.warning),
            ])),
          ]);
        },
      ),
    ]),
  );
}
