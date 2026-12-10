import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/utils/qty.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../domain/models.dart';

String stockLabel(ProductRow p) {
  final base = '${Qty.format(p.stockMilli)} ${p.baseUnit}';
  final u = p.defaultUnit;
  if (u != null && u.factorMilli > 1000) {
    final inUnit = p.stockMilli * 1000 ~/ u.factorMilli;
    return '$base  (≈ ${Qty.format(inUnit)} ${u.name})';
  }
  return base;
}

class InventoryScreen extends ConsumerStatefulWidget {
  const InventoryScreen({super.key});

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen> {
  final TextEditingController _q = TextEditingController();
  StockFilter _filter = StockFilter.all;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(productRepositoryProvider);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Stock'),
        actions: [
          IconButton(tooltip: 'Scan barcode', icon: const Icon(Icons.qr_code_scanner_rounded), onPressed: () => context.push('/scan')),
          IconButton(tooltip: 'Stock ledger', icon: const Icon(Icons.history_rounded), onPressed: () => context.push('/ledger')),
          IconButton(tooltip: 'Add product', icon: const Icon(Icons.add_circle_outline_rounded), onPressed: () => context.push('/product/new')),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: TextField(
            controller: _q,
            decoration: fieldDecoration(
              'Find a product',
              hint: 'Product name or barcode',
              suffixIcon: IconButton(onPressed: () => setState(_q.clear), icon: const Icon(Icons.close_rounded)),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        SizedBox(
          height: 42,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final f in const {
                StockFilter.all: 'All products',
                StockFilter.low: 'Low stock',
                StockFilter.out: 'Out of stock',
              }.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(f.value),
                    selected: _filter == f.key,
                    onSelected: (_) => setState(() => _filter = f.key),
                    selectedColor: AppColors.blueBg,
                    labelStyle: TextStyle(color: _filter == f.key ? AppColors.blue : AppColors.textMuted, fontWeight: FontWeight.w800, fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 5),
        Expanded(
          child: StreamBuilder<List<ProductRow>>(
            stream: repo.watchList(query: _q.text, filter: _filter),
            builder: (context, snap) {
              if (snap.hasError) return Center(child: Text('Stock could not load: ${snap.error}', style: const TextStyle(color: AppColors.error)));
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final rows = snap.data!;
              if (rows.isEmpty) {
                return EmptyState(
                  icon: Icons.inventory_2_outlined,
                  message: _q.text.isEmpty && _filter == StockFilter.all ? 'No products added yet.' : 'No products match this search or filter.',
                  action: _q.text.isEmpty && _filter == StockFilter.all
                      ? FilledButton.icon(onPressed: () => context.push('/product/new'), icon: const Icon(Icons.add), label: const Text('Add first product'))
                      : null,
                );
              }
              final low = rows.where((p) => p.isLow && p.stockMilli > 0).length;
              final out = rows.where((p) => p.stockMilli <= 0).length;
              return Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 5, 16, 8),
                  child: Row(children: [
                    Text('${rows.length} products', style: const TextStyle(fontSize: 11, color: AppColors.textMuted, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    if (low > 0) _CountLabel('$low low', AppColors.warning),
                    if (low > 0 && out > 0) const SizedBox(width: 7),
                    if (out > 0) _CountLabel('$out out', AppColors.error),
                  ]),
                ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 105),
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final p = rows[i];
                      final outOfStock = p.stockMilli <= 0;
                      final lowStock = p.isLow && !outOfStock;
                      final stateColor = outOfStock ? AppColors.error : (lowStock ? AppColors.warning : AppColors.emerald);
                      return Material(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(15),
                        child: InkWell(
                          onTap: () => context.push('/product/${p.id}'),
                          borderRadius: BorderRadius.circular(15),
                          child: Padding(
                            padding: const EdgeInsets.all(11),
                            child: Row(children: [
                              _ProductThumb(productId: p.id),
                              const SizedBox(width: 11),
                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.navy)),
                                const SizedBox(height: 4),
                                Text(stockLabel(p), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: AppColors.textMuted, fontWeight: FontWeight.w600)),
                                const SizedBox(height: 6),
                                Align(alignment: Alignment.centerLeft, child: _StatusPill(outOfStock ? 'Out of stock' : (lowStock ? 'Low stock' : 'In stock'), color: stateColor)),
                              ])),
                              const SizedBox(width: 8),
                              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                Text(p.defaultUnit == null || p.defaultUnit!.salePricePaise <= 0 ? 'Price not set' : Money.format(p.defaultUnit!.salePricePaise, trimZeros: true), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: p.defaultUnit == null || p.defaultUnit!.salePricePaise <= 0 ? AppColors.warning : AppColors.text)),
                                if (p.defaultUnit != null) Text('per ${p.defaultUnit!.name}', style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
                                if (p.barcode != null && p.barcode!.isNotEmpty) const Padding(padding: EdgeInsets.only(top: 5), child: Icon(Icons.qr_code_2_rounded, size: 16, color: AppColors.textMuted)),
                              ]),
                            ]),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ]);
            },
          ),
        ),
      ]),
    );
  }
}

class _ProductThumb extends ConsumerWidget {
  const _ProductThumb({required this.productId});
  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(productRepositoryProvider);
    return StreamBuilder<Uint8List?>(
      stream: repo.watchImageBytes(productId),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes != null && bytes.isNotEmpty) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(bytes, width: 54, height: 54, fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const _PhotoPlaceholder()),
          );
        }
        return const _PhotoPlaceholder();
      },
    );
  }
}

class _PhotoPlaceholder extends StatelessWidget {
  const _PhotoPlaceholder();

  @override
  Widget build(BuildContext context) => Container(
        width: 54,
        height: 54,
        decoration: BoxDecoration(color: AppColors.blueBg, borderRadius: BorderRadius.circular(12)),
        child: const Icon(Icons.inventory_2_outlined, color: AppColors.blue, size: 25),
      );
}

class _CountLabel extends StatelessWidget {
  const _CountLabel(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(text, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: color));
}

class _StatusPill extends StatelessWidget {
  const _StatusPill(this.text, {required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: color.withAlpha(18), borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w800)),
      );
}
