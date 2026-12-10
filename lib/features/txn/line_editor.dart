import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/utils/qty.dart';
import '../../core/widgets/common.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import 'cart_controller.dart';

enum LineEditAction { saved, deleted }

/// Bottom sheet to edit quantity, unit, rate (and batch / expiry for incoming stock).
Future<LineEditAction?> editLine(BuildContext context, CartLine line, TxnType type) {
  return showModalBottomSheet<LineEditAction>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    builder: (_) => _LineEditor(line: line, type: type),
  );
}

class _LineEditor extends StatefulWidget {
  const _LineEditor({required this.line, required this.type});
  final CartLine line;
  final TxnType type;

  @override
  State<_LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends State<_LineEditor> {
  late UnitOption _unit = widget.line.unit;
  late final TextEditingController _qty = TextEditingController(text: widget.line.qtyMilli > 0 ? Qty.format(widget.line.qtyMilli) : '');
  late final TextEditingController _rate = TextEditingController(
      text: widget.line.ratePaise == null ? '' : _plain(widget.line.ratePaise!));
  late final TextEditingController _batch = TextEditingController(text: widget.line.batchNo ?? '');
  DateTime? _expiry;
  String? _error;
  int? _ambiguous;

  @override
  void initState() {
    super.initState();
    _expiry = widget.line.expiry;
    _ambiguous = widget.line.ratePaise == null ? widget.line.ambiguousAmountPaise : null;
  }

  static String _plain(int paise) => Money.format(paise, symbol: false).replaceAll(',', '').replaceFirst(RegExp(r'\.00$'), '');

  @override
  void dispose() {
    _qty.dispose();
    _rate.dispose();
    _batch.dispose();
    super.dispose();
  }

  int _masterPrice(TxnType t) => (t == TxnType.sale || t == TxnType.saleReturn) ? _unit.salePricePaise : _unit.costPricePaise;

  void _pickUnit(UnitOption u) {
    final old = _unit;
    final masterPrice = widget.type == TxnType.sale || widget.type == TxnType.saleReturn ? u.salePricePaise : u.costPricePaise;
    final current = Money.parse(_rate.text);
    setState(() {
      _unit = u;
      if (masterPrice > 0) {
        _rate.text = _plain(masterPrice);
      } else if (current != null && current > 0) {
        final scaled = (current * u.factorMilli + old.factorMilli ~/ 2) ~/ old.factorMilli;
        _rate.text = _plain(scaled);
      }
      _ambiguous = null;
    });
  }

  void _save() {
    final q = Qty.parse(_qty.text);
    if (q == null || q <= 0) {
      setState(() => _error = context.t('err_qty'));
      return;
    }
    int? rate;
    if (widget.type.needsRate) {
      rate = Money.parse(_rate.text);
      if ((rate == null || rate <= 0) && widget.type.isMoney) {
        setState(() => _error = context.t('err_rate'));
        return;
      }
    }
    final l = widget.line;
    l.qtyMilli = q;
    l.unit = _unit;
    l.ratePaise = (rate == null || rate <= 0) ? null : rate;
    l.ambiguousAmountPaise = null;
    l.batchNo = _batch.text.trim().isEmpty ? null : _batch.text.trim();
    l.expiry = _expiry;
    l.flags.clear();
    l.voiceDraft = null;
    Navigator.pop(context, LineEditAction.saved);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.type;
    final qtyMilli = Qty.parse(_qty.text) ?? 0;
    final rate = Money.parse(_rate.text) ?? 0;
    final lineTotal = (qtyMilli * rate + 500) ~/ 1000;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.line.productName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _qty,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: fieldDecoration(context.t('quantity')),
                  onChanged: (_) => setState(() => _error = null),
                ),
              ),
              if (t.needsRate) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _rate,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: fieldDecoration('${context.t('rate')} / ${_unit.name}', prefixText: '₹ '),
                    onChanged: (_) => setState(() {
                      _error = null;
                      _ambiguous = null;
                    }),
                  ),
                ),
              ],
            ]),
            if (t.needsRate && (Money.parse(_rate.text) ?? 0) <= 0 && _masterPrice(t) > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.price_check),
                  label: Text('${context.t('use_product_price')}: ${Money.format(_masterPrice(t), trimZeros: true)}'),
                  onPressed: () => setState(() => _rate.text = _plain(_masterPrice(t))),
                ),
              ),
            if (_ambiguous != null) ...[
              const SizedBox(height: 10),
              Panel(
                color: AppColors.warningBg,
                borderColor: AppColors.warning,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${context.t('amount_heard')}: ${Money.format(_ambiguous!, trimZeros: true)}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    OutlinedButton(
                      onPressed: () => setState(() {
                        _rate.text = _plain(_ambiguous!);
                        _ambiguous = null;
                      }),
                      child: Text('${Money.format(_ambiguous!, trimZeros: true)} ${context.t('per')} ${_unit.name}'),
                    ),
                    if (qtyMilli > 0)
                      OutlinedButton(
                        onPressed: () => setState(() {
                          final per = (_ambiguous! * 1000 + qtyMilli ~/ 2) ~/ qtyMilli;
                          _rate.text = _plain(per);
                          _ambiguous = null;
                        }),
                        child: Text('${Money.format(_ambiguous!, trimZeros: true)} ${context.t('total')}'),
                      ),
                  ]),
                ]),
              ),
            ],
            const SizedBox(height: 12),
            if (widget.line.units.length > 1)
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final u in widget.line.units)
                  ChoiceChip(
                    label: Text(u.name),
                    selected: u.name == _unit.name,
                    onSelected: (_) => _pickUnit(u),
                  ),
              ]),
            if (t.isIncoming && t != TxnType.saleReturn && t != TxnType.adjustIn) ...[
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: TextField(controller: _batch, decoration: fieldDecoration(context.t('batch_no')))),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.event),
                    label: Text(_expiry == null ? context.t('expiry') : Fmt.date(_expiry!)),
                    onPressed: () async {
                      final now = DateTime.now();
                      final d = await showDatePicker(
                        context: context,
                        initialDate: _expiry ?? now.add(const Duration(days: 365)),
                        firstDate: DateTime(now.year - 1),
                        lastDate: DateTime(now.year + 15),
                      );
                      if (d != null) setState(() => _expiry = DateTime(d.year, d.month, d.day));
                    },
                  ),
                ),
                if (_expiry != null) IconButton(onPressed: () => setState(() => _expiry = null), icon: const Icon(Icons.clear)),
              ]),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 14),
            if (t.needsRate)
              Align(alignment: Alignment.centerRight, child: Text('${context.t('amount')}: ${Money.format(lineTotal)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
            const SizedBox(height: 12),
            Row(children: [
              IconButton(
                onPressed: () => Navigator.pop(context, LineEditAction.deleted),
                icon: const Icon(Icons.delete_outline, color: AppColors.error),
                tooltip: context.t('remove'),
              ),
              const SizedBox(width: 8),
              Expanded(child: FilledButton(onPressed: _save, child: Text(context.t('done')))),
            ]),
          ]),
        ),
      ),
    );
  }
}
