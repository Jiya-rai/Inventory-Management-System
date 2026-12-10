import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/qty.dart';
import '../../core/widgets/common.dart';
import '../../data/repositories/warehouse_repository.dart';

class WarehouseScreen extends ConsumerStatefulWidget {
  const WarehouseScreen({super.key, this.initialName, this.initialActiveId});
  final String? initialName;
  final String? initialActiveId;
  @override
  ConsumerState<WarehouseScreen> createState() => _WarehouseScreenState();
}

class _WarehouseScreenState extends ConsumerState<WarehouseScreen> {
  late Future<_PageData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
    if (widget.initialName?.trim().isNotEmpty == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _add(initialName: widget.initialName);
      });
    } else if (widget.initialActiveId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _confirmActivate(widget.initialActiveId!);
      });
    }
  }

  Future<_PageData> _load() async {
    final repo = ref.read(warehouseRepositoryProvider);
    final rows = await repo.list();
    final activeId = await repo.activeId();
    final active = rows.where((w) => w.id == activeId).firstOrNull;
    final products = active == null ? <WarehouseProductBalance>[] : await repo.products(active.id);
    return _PageData(rows, activeId, products);
  }

  void _reload() => setState(() => _future = _load());

  Future<void> _add({String? initialName}) async {
    final name = TextEditingController(text: initialName ?? '');
    final aliases = TextEditingController();
    final address = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Add godown'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, autofocus: true, decoration: fieldDecoration('Godown name')),
        const SizedBox(height: 8),
        TextField(controller: aliases, decoration: fieldDecoration('Voice aliases', hint: 'shop, dukaan, store')),
        const SizedBox(height: 8),
        TextField(controller: address, decoration: fieldDecoration('Address (optional)')),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create'))],
    ));
    if (ok == true && mounted) {
      try {
        await ref.read(warehouseRepositoryProvider).create(name: name.text, aliases: aliases.text, address: address.text);
        if (mounted) toast(context, 'Godown created');
        _reload();
      } catch (e) { if (mounted) toast(context, friendlyError(e), error: true); }
    }
    name.dispose(); aliases.dispose(); address.dispose();
  }

  Future<void> _activate(String id) async {
    try {
      await ref.read(warehouseRepositoryProvider).setActive(id);
      _reload();
      if (mounted) toast(context, 'Active stock location changed');
    } catch (e) { if (mounted) toast(context, friendlyError(e), error: true); }
  }

  Future<void> _confirmActivate(String id) async {
    final row = (await ref.read(warehouseRepositoryProvider).list())
        .where((w) => w.id == id && w.isActive).firstOrNull;
    if (row == null || !mounted) {
      if (mounted) toast(context, 'That godown is not available.', error: true);
      return;
    }
    final ok = await confirmDialog(context,
      title: 'Change active godown?',
      message: 'Set ${row.name} as the active stock location? New purchases, sales, returns and adjustments will use this godown. Existing records will not move.');
    if (ok && mounted) await _activate(id);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Godowns'), actions: [IconButton(onPressed: _reload, icon: const Icon(Icons.refresh_rounded))]),
    body: FutureBuilder<_PageData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snap.hasError) return Center(child: Text(friendlyError(snap.error ?? StateError('Godowns could not be loaded'))));
        final data = snap.data!;
        final active = data.rows.where((w) => w.id == data.activeId).firstOrNull;
        return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 30), children: [
          Panel(color: AppColors.blueBg, borderColor: AppColors.blue.withAlpha(45), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Active stock location', style: TextStyle(fontSize: 11, color: AppColors.textMuted, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: active?.id, isExpanded: true, decoration: fieldDecoration('Choose godown'),
              items: [for (final w in data.rows.where((e) => e.isActive)) DropdownMenuItem(value: w.id, child: Text(w.name))],
              onChanged: (id) { if (id != null) _activate(id); },
            ),
            const SizedBox(height: 7),
            const Text('New purchases, sales, returns and stock adjustments are recorded in this location. Each entry shows the godown it will use.', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
          ])),
          const SizedBox(height: 12),
          Row(children: [const Expanded(child: SectionTitle('All godowns', icon: Icons.warehouse_outlined)), FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add, size: 18), label: const Text('Add'))]),
          for (final w in data.rows) Padding(padding: const EdgeInsets.only(bottom: 8), child: Panel(child: Row(children: [
            Icon(Icons.warehouse_outlined, color: w.id == data.activeId ? AppColors.emerald : AppColors.textMuted),
            const SizedBox(width: 9),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(w.name, style: const TextStyle(fontWeight: FontWeight.w900)), if (w.address?.isNotEmpty == true) Text(w.address!, style: const TextStyle(fontSize: 10, color: AppColors.textMuted)), if (w.isDefault) const Text('Default godown', style: TextStyle(fontSize: 10, color: AppColors.textMuted))])),
            if (w.id == data.activeId) const Chip(label: Text('Active'), visualDensity: VisualDensity.compact) else TextButton(onPressed: () => _activate(w.id), child: const Text('Activate')),
          ]))),
          const SizedBox(height: 8),
          Row(children: [const Expanded(child: SectionTitle('Stock in active godown', icon: Icons.inventory_2_outlined)), Text('${data.products.length} products', style: const TextStyle(fontSize: 11, color: AppColors.textMuted))]),
          if (data.products.isEmpty) const EmptyState(icon: Icons.inventory_2_outlined, message: 'No stock in this godown yet.'),
          for (final p in data.products) Panel(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9), child: Row(children: [Expanded(child: Text(p.productName, style: const TextStyle(fontWeight: FontWeight.w800)),), Text('${Qty.format(p.balanceMilli)} ${p.baseUnit}', style: TextStyle(fontWeight: FontWeight.w900, color: p.balanceMilli < 0 ? AppColors.error : AppColors.emerald))])),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: () => context.push('/warehouse-transfer'), icon: const Icon(Icons.swap_horiz_rounded), label: const Text('Transfer stock between godowns')),
        ]);
      },
    ),
  );
}

class _PageData {
  const _PageData(this.rows, this.activeId, this.products);
  final List<WarehouseInfo> rows;
  final String activeId;
  final List<WarehouseProductBalance> products;
}
