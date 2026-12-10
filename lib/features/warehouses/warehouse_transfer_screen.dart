import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/utils/ids.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/utils/qty.dart';
import '../../core/widgets/common.dart';
import '../../data/repositories/warehouse_repository.dart';
import '../../voice/nlp/assistant_action.dart';

class WarehouseTransferScreen extends ConsumerStatefulWidget {
  const WarehouseTransferScreen({super.key, this.transcript, this.action});
  final String? transcript;
  final AssistantAction? action;
  @override
  ConsumerState<WarehouseTransferScreen> createState() => _WarehouseTransferScreenState();
}

class _WarehouseTransferScreenState extends ConsumerState<WarehouseTransferScreen> {
  late Future<List<WarehouseInfo>> _warehousesFuture;
  String? _fromId;
  String? _toId;
  String? _batchId;
  List<WarehouseBatchBalance> _batches = [];
  final _qty = TextEditingController();
  final _note = TextEditingController();
  bool _loadingBatches = false;
  bool _saving = false;
  final String _transferUuid = newId();

  @override
  void initState() {
    super.initState();
    if (widget.transcript?.isNotEmpty == true) _note.text = widget.transcript!;
    _warehousesFuture = _loadWarehouses();
  }

  Future<List<WarehouseInfo>> _loadWarehouses() async {
    final repo = ref.read(warehouseRepositoryProvider);
    final rows = await repo.list();
    final activeRows = rows.where((w) => w.isActive).toList();
    final requestedFrom = widget.action?.warehouseFromId;
    final requestedTo = widget.action?.warehouseToId;
    final activeId = await repo.activeId();
    _fromId = activeRows.any((w) => w.id == requestedFrom)
        ? requestedFrom
        : activeRows.any((w) => w.id == activeId) ? activeId : activeRows.firstOrNull?.id;
    if (activeRows.any((w) => w.id == requestedTo && w.id != _fromId)) {
      _toId = requestedTo;
    } else if (widget.action?.warehouseToName != null) {
      // Voice explicitly mentioned a destination that could not be resolved.
      // Leave it blank instead of silently choosing a different godown.
      _toId = null;
    } else {
      _toId = activeRows.where((w) => w.id != _fromId).firstOrNull?.id;
    }
    if (_fromId != null) await _loadBatches(_fromId!);
    return rows;
  }

  Future<void> _loadBatches(String id) async {
    setState(() => _loadingBatches = true);
    try {
      final rows = await ref.read(warehouseRepositoryProvider).batches(id);
      if (!mounted) return;
      setState(() {
        _batches = rows;
        if (widget.action?.productId != null) {
          final match = _batches.where((b) => b.productId == widget.action!.productId).firstOrNull;
          _batchId = match?.batchId;
          // Never substitute an unrelated product if the spoken product has
          // no stock in the chosen source godown.
        } else if (widget.action != null) {
          // For a voice request, never auto-pick an unrelated product/lot if
          // product recognition failed. The user must choose it explicitly.
          _batchId = null;
        } else if (_batchId == null || !_batches.any((b) => b.batchId == _batchId)) {
          _batchId = _batches.firstOrNull?.batchId;
        }
        if (widget.action?.quantityBaseMilli != null && widget.action!.quantityBaseMilli! > 0) {
          _qty.text = Qty.format(widget.action!.quantityBaseMilli!);
        }
        if (_note.text.isEmpty && widget.transcript?.isNotEmpty == true) _note.text = widget.transcript!;
      });
    } catch (e) { if (mounted) toast(context, friendlyError(e), error: true); }
    finally { if (mounted) setState(() => _loadingBatches = false); }
  }

  Future<void> _save() async {
    final batch = _batches.where((b) => b.batchId == _batchId).firstOrNull;
    final qty = Qty.parse(_qty.text);
    if (_fromId == null || _toId == null || _fromId == _toId || batch == null || qty == null || qty <= 0) {
      toast(context, 'Choose different godowns, a batch and a valid quantity.', error: true); return;
    }
    if (qty > batch.balanceMilli) { toast(context, 'Only ${Qty.format(batch.balanceMilli)} ${batch.baseUnit} available.', error: true); return; }
    final warehouses = await ref.read(warehouseRepositoryProvider).list();
    if (!mounted) return;
    final fromName = warehouses.where((w) => w.id == _fromId).firstOrNull?.name ?? 'Source godown';
    final toName = warehouses.where((w) => w.id == _toId).firstOrNull?.name ?? 'Destination godown';
    final confirmed = await confirmDialog(context, title: 'Confirm stock transfer', message: 'Move ${Qty.format(qty)} ${batch.baseUnit} of ${batch.productName}, lot ${batch.batchNo}, from $fromName to $toName? Available now: ${Qty.format(batch.balanceMilli)} ${batch.baseUnit}. The destination will receive the same original lot and supplier source.');
    if (!confirmed || !mounted) return;
    setState(() => _saving = true);
    try {
      await ref.read(warehouseRepositoryProvider).transfer(
        uuid: _transferUuid, fromWarehouseId: _fromId!, toWarehouseId: _toId!,
        batchId: batch.batchId, qtyBaseMilli: qty,
        note: _note.text.trim().isEmpty ? widget.transcript : _note.text.trim(),
      );
      if (mounted) { toast(context, 'Stock transferred successfully'); Navigator.of(context).pop(); }
    } catch (e) { if (mounted) toast(context, friendlyError(e), error: true); }
    finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  void dispose() { _qty.dispose(); _note.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Stock transfer')),
    body: FutureBuilder<List<WarehouseInfo>>(
      future: _warehousesFuture,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snap.hasError) return Center(child: Text(friendlyError(snap.error ?? StateError('Godowns could not be loaded'))));
        final warehouses = snap.data!.where((w) => w.isActive).toList();
        if (warehouses.length < 2) return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Create at least two godowns before transferring stock.')));
        final batch = _batches.where((b) => b.batchId == _batchId).firstOrNull;
        return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 28), children: [
          if (widget.transcript?.isNotEmpty == true) Panel(color: AppColors.blueBg, child: Text('Voice request: “${widget.transcript}”\nReview all fields before confirmation.', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
          Panel(child: Column(children: [
            DropdownButtonFormField<String>(
              initialValue: _fromId, isExpanded: true, decoration: fieldDecoration('From godown'),
              items: [for (final w in warehouses) DropdownMenuItem(value: w.id, child: Text(w.name))],
              onChanged: _saving ? null : (id) async {
                if (id == null) return;
                setState(() {
                  _fromId = id;
                  _batchId = null;
                  if (_toId == id) {
                    _toId = warehouses.where((w) => w.id != id).firstOrNull?.id;
                  }
                });
                await _loadBatches(id);
              },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _toId, isExpanded: true, decoration: fieldDecoration('To godown'),
              items: [for (final w in warehouses.where((w) => w.id != _fromId)) DropdownMenuItem(value: w.id, child: Text(w.name))],
              onChanged: _saving ? null : (id) => setState(() => _toId = id),
            ),
            const SizedBox(height: 10),
            if (_loadingBatches) const LinearProgressIndicator(),
            DropdownButtonFormField<String>(
              initialValue: _batchId, isExpanded: true, decoration: fieldDecoration('Product • batch • available'),
              items: [for (final b in _batches) DropdownMenuItem(value: b.batchId, child: Text('${b.productName} • ${b.batchNo} • ${Qty.format(b.balanceMilli)} ${b.baseUnit}', overflow: TextOverflow.ellipsis))],
              onChanged: _saving ? null : (id) => setState(() { _batchId = id; _qty.clear(); }),
            ),
            if (batch != null) ...[
              const SizedBox(height: 8),
              _detail('Original supplier', batch.supplierName ?? 'Opening / adjustment'),
              _detail('Batch cost', '${Money.format(batch.costPerBaseUnitPaise, trimZeros: true)} / ${batch.baseUnit}'),
              if (batch.expiryDate != null) _detail('Expiry', '${batch.expiryDate!.day.toString().padLeft(2, '0')}-${batch.expiryDate!.month.toString().padLeft(2, '0')}-${batch.expiryDate!.year}'),
            ],
            const SizedBox(height: 10),
            TextField(controller: _qty, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: fieldDecoration('Quantity in base unit', hint: batch == null ? 'e.g. 10' : 'Available ${Qty.format(batch.balanceMilli)} ${batch.baseUnit}')),
            const SizedBox(height: 10),
            TextField(controller: _note, decoration: fieldDecoration('Note (optional)')),
          ])),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: _saving ? null : _save, icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check_circle_outline), label: Text(_saving ? 'Transferring…' : 'Review & transfer')),
          const Padding(padding: EdgeInsets.only(top: 8), child: Text('The original batch and supplier are preserved. Transfer is atomic and does not change total business stock.', style: TextStyle(color: AppColors.textMuted, fontSize: 11))),
        ]);
      },
    ),
  );

  Widget _detail(String label, String value) => Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(children: [Expanded(child: Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 11))), Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11))]));
}
