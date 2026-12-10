import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/transaction_engine.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/utils/qty.dart';
import '../../core/widgets/common.dart';
import '../../data/db/db_providers.dart';
import '../../data/repositories/warehouse_repository.dart';
import '../../data/repositories/settings_repository.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../voice/nlp/draft_resolver.dart';
import '../../voice/nlp/voice_draft.dart';
import '../../voice/nlp/voice_guard.dart';
import 'cart_controller.dart';
import 'line_editor.dart';
import 'pickers.dart';

/// One screen for every stock/money entry: sale (billing), purchase, returns, adjustments,
/// damage, expired stock, opening stock - and for confirming a voice draft.
class TxnEntryScreen extends ConsumerStatefulWidget {
  const TxnEntryScreen({super.key, this.type, this.draft, this.embedded = false});

  final TxnType? type;
  final VoiceDraft? draft;

  /// true when shown as the Billing tab (no back button, resets after saving)
  final bool embedded;

  @override
  ConsumerState<TxnEntryScreen> createState() => _TxnEntryScreenState();
}

class _TxnEntryScreenState extends ConsumerState<TxnEntryScreen> {
  late final CartController c = CartController(type: widget.type);
  final TextEditingController _search = TextEditingController();
  final FocusNode _focus = FocusNode();
  final TextEditingController _note = TextEditingController();
  bool _saving = false;
  late Future<WarehouseInfo?> _openedWarehouseFuture;
  late Future<String> _openedWarehouseIdFuture;
  final Map<String, Future<List<ReturnableSaleBatchRow>>> _saleReturnLotsFutures = {};
  final Map<String, Future<Uint8List?>> _productImageFutures = {};

  static const List<TxnType> _confirmTypes = [
    TxnType.sale,
    TxnType.purchase,
    TxnType.saleReturn,
    TxnType.purchaseReturn,
    TxnType.adjustIn,
    TxnType.adjustOut,
    TxnType.damage,
    TxnType.expired,
  ];

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
    final warehouses = ref.read(warehouseRepositoryProvider);
    _openedWarehouseFuture = warehouses.active();
    _openedWarehouseIdFuture = warehouses.activeId();
    if (widget.draft != null) _loadDraft(widget.draft!);
  }

  @override
  void dispose() {
    c.dispose();
    _search.dispose();
    _focus.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<Uint8List?> _productImageFuture(String productId) =>
      _productImageFutures.putIfAbsent(
        productId,
        () => ref.read(productRepositoryProvider).imageBytesOf(productId),
      );

  Future<void> _loadDraft(VoiceDraft d) async {
    final repo = ref.read(productRepositoryProvider);
    final sourceLines = d.lines.isNotEmpty
        ? d.lines
        : <VoiceDraftLine>[VoiceDraftLine.fromDraft(d)];
    final rows = <String, ProductRow>{};
    final unitsByProduct = <String, List<UnitOption>>{};
    for (final line in sourceLines) {
      final id = line.productId;
      if (id == null || rows.containsKey(id)) continue;
      final row = await repo.getRow(id);
      if (row == null) continue;
      rows[id] = row;
      unitsByProduct[id] = await repo.unitsOf(id);
    }
    final firstId = sourceLines.first.productId;
    if (!mounted) return;
    c.loadDraft(
      d,
      product: firstId == null ? null : rows[firstId],
      units: firstId == null ? const [] : (unitsByProduct[firstId] ?? const []),
      productsById: rows,
      unitsByProduct: unitsByProduct,
    );
  }

  // ------------------------------------------------------------ actions
  int _defaultRate(TxnType t, UnitOption u) {
    switch (t) {
      case TxnType.sale:
      case TxnType.saleReturn:
        return u.salePricePaise;
      case TxnType.purchase:
      case TxnType.purchaseReturn:
      case TxnType.opening:
        return u.costPricePaise;
      default:
        return 0;
    }
  }

  Future<void> _addProduct(ProductRow p) async {
    final t = c.type;
    if (t == null) {
      toast(context, context.t('err_type'), error: true);
      return;
    }
    final units = await ref.read(productRepositoryProvider).unitsOf(p.id);
    if (units.isEmpty) return;
    final unit = units.firstWhere((u) => u.isDefault, orElse: () => units.first);
    final line = c.addProduct(product: p, units: units, ratePaise: _defaultRate(t, unit), unit: unit);
    _search.clear();
    _focus.unfocus();
    if (t.isMoney && line.ratePaise == null && mounted) await _edit(line);
  }

  Future<void> _scan() async {
    final code = await context.push<String>('/scan');
    if (code == null || !mounted) return;
    final p = await ref.read(productRepositoryProvider).findByBarcode(code);
    if (!mounted) return;
    if (p == null) {
      toast(context, '${context.t('barcode_not_found')}: $code', error: true);
    } else {
      await _addProduct(p);
    }
  }

  /// Type used to render lines while the type of a voice draft is still undecided.
  TxnType _shownType() {
    final t = c.type;
    if (t != null) return t;
    return (c.typeOptions.isNotEmpty && !c.typeOptions.any((o) => o.needsRate)) ? TxnType.adjustIn : TxnType.sale;
  }

  Future<void> _edit(CartLine l) async {
    final r = await editLine(context, l, _shownType());
    if (r == LineEditAction.deleted) c.removeLine(l.id);
    c.touch();
  }

  Future<void> _setLineProduct(CartLine l, ProductRow p) async {
    final units = await ref.read(productRepositoryProvider).unitsOf(p.id);
    if (units.isEmpty) return;
    l.productId = p.id;
    l.productName = p.name;
    l.baseUnit = p.baseUnit;
    l.units = units;
    l.gstBps = p.gstBps;
    l.batchId = null;
    l.batchNo = null;
    final d = widget.draft;
    if (d != null) {
      final lineDraft = l.voiceDraft?.toDraft(
            transcript: d.transcript,
            type: c.type,
          ) ??
          d;
      final res = DraftResolver.resolve(
        draft: lineDraft,
        units: units,
        baseUnit: p.baseUnit,
        needsRate: c.type?.needsRate ?? true,
      );
      l.unit = res.unit;
      l.ratePaise = res.ratePaise;
      l.ambiguousAmountPaise = res.ambiguousAmountPaise;
      l.flags = {
        ...?l.voiceDraft?.missing.where((f) => f != DraftField.product),
        ...?l.voiceDraft?.uncertain.where((f) => f != DraftField.product),
        ...res.uncertain.where((f) => f != DraftField.product),
      };
      l.productSuggestions = [];
      l.voiceDraft = null;
    } else {
      l.unit = units.firstWhere((u) => u.isDefault, orElse: () => units.first);
      l.flags = {};
    }
    c.touch();
    if ((c.type?.isMoney ?? false) && (l.ratePaise ?? 0) <= 0 && mounted) await _edit(l);
  }

  Future<void> _pickForLine(CartLine l) async {
    final p = await pickProduct(context);
    if (p != null) await _setLineProduct(l, p);
  }

  Future<void> _pickParty() async {
    final kind = c.type?.partyKind;
    if (kind == null) return;
    final p = await pickParty(context, kind);
    if (p != null) c.setParty(p.id, p.name, kind: kind);
  }

  Future<int?> _askAmount(String title, int initial) async {
    final ctrl = TextEditingController(text: initial > 0 ? Money.format(initial, symbol: false).replaceAll(',', '').replaceFirst(RegExp(r'\.00$'), '') : '');
    final r = await showDialog<int?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: fieldDecoration(ctx.t('amount'), prefixText: '₹ '),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.t('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, Money.parse(ctrl.text) ?? 0), child: Text(ctx.t('done'))),
        ],
      ),
    );
    ctrl.dispose();
    return r;
  }

  Future<void> _save(AppSettings s) async {
    final problems = c.problems(s);
    if (problems.isNotEmpty) {
      toast(context, context.t(problems.first), error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final req = c.toRequest(s, warehouseId: await _openedWarehouseIdFuture);
      final res = await ref.read(transactionEngineProvider).post(req);
      if (!mounted) return;
      if (req.transcript != null) VoiceGuard.remember(req.transcript!);
      final id = res.txn.id;
      final t = c.type!;
      if (res.duplicate) toast(context, context.t('already_saved'));
      if (widget.embedded) c.reset();
      if (t.isMoney) {
        if (widget.embedded) {
          context.push('/receipt/$id');
        } else {
          context.pushReplacement('/receipt/$id');
        }
      } else {
        toast(context, context.t('saved'));
        if (!widget.embedded) context.pop();
      }
    } on EngineException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } catch (e) {
      if (mounted) toast(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider).valueOrNull ?? const AppSettings();
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final t = c.type;
        final totals = c.totals(settings);
        final isDraft = widget.draft != null;
        final title = t == null ? context.t('confirm') : context.t(t.labelKey);
        return Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: !widget.embedded,
            title: Text(isDraft ? '${context.t('confirm')}: $title' : (widget.embedded ? 'Create bill' : title)),
            actions: [
              if (widget.embedded) ...[
                IconButton(tooltip: context.t('voice'), icon: const Icon(Icons.mic), onPressed: () => context.push('/voice')),
                IconButton(
                  tooltip: context.t('clear'),
                  icon: const Icon(Icons.delete_sweep_outlined),
                  onPressed: c.lines.isEmpty ? null : () async {
                    if (await confirmDialog(context, title: context.t('clear'), message: context.t('clear_cart_q'))) c.reset();
                  },
                ),
              ],
            ],
          ),
          body: Column(children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
                children: [
                  FutureBuilder<WarehouseInfo?>(
                    future: _openedWarehouseFuture,
                    builder: (context, snap) => snap.data == null ? const SizedBox.shrink() : Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: Panel(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                        child: Row(children: [
                          const Icon(Icons.warehouse_outlined, size: 18, color: AppColors.blue),
                          const SizedBox(width: 8),
                          const Text('Stock location', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                          const Spacer(),
                          Text(snap.data!.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.navy)),
                        ]),
                      ),
                    ),
                  ),
                  if (c.transcript != null) ...[
                    _voiceBanner(context),
                    const SectionTitle('Confirm every detail before saving', icon: Icons.fact_check_outlined),
                  ],
                  if (widget.embedded && c.lines.isEmpty) _billingVoicePrompt(context),
                  if (isDraft || t == null) _typeChips(context),
                  if (t?.partyKind != null) _partyTile(context, t!),
                  const SizedBox(height: 8),
                  if (t != null) _searchBox(context),
                  const SizedBox(height: 8),
                  for (final l in c.lines) Padding(padding: const EdgeInsets.only(bottom: 8), child: _lineCard(context, l, _shownType())),
                  if (c.lines.isEmpty && t != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: EmptyState(icon: Icons.shopping_cart_outlined, message: context.t('cart_empty')),
                    ),
                  if (t != null && c.lines.isNotEmpty && t.isMoney) _totalsPanel(context, totals),
                  if (t != null && c.lines.isNotEmpty && t.isMoney) _paymentPanel(context, t, totals.total),
                  if (t != null && c.lines.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _note,
                      decoration: fieldDecoration(context.t('note')),
                      onChanged: (v) => c.note = v,
                    ),
                  ],
                  if (c.hasFlags) _ackTile(context),
                  const SizedBox(height: 90),
                ],
              ),
            ),
            _bottomBar(context, settings, totals, t, isDraft: isDraft),
          ]),
        );
      },
    );
  }


  Widget _billingVoicePrompt(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Panel(
          color: AppColors.navy,
          borderColor: AppColors.navy,
          child: Row(children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: Colors.white.withAlpha(18), borderRadius: BorderRadius.circular(13)),
              child: const Icon(Icons.mic_rounded, color: Colors.white, size: 23),
            ),
            const SizedBox(width: 10),
            const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Create bill by voice', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13)),
              SizedBox(height: 3),
              Text('Say the customer, products and quantities', style: TextStyle(color: Color(0xFFDCE8FF), fontSize: 10)),
            ])),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AppColors.blue, minimumSize: const Size(76, 42), padding: const EdgeInsets.symmetric(horizontal: 10)),
              onPressed: () => context.push('/voice'),
              child: const Text('Speak', style: TextStyle(fontWeight: FontWeight.w900)),
            ),
          ]),
        ),
      );

  Widget _voiceBanner(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Panel(
          color: AppColors.warningBg,
          borderColor: AppColors.warning,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.mic, size: 18, color: AppColors.warning),
              const SizedBox(width: 6),
              Text(context.t('heard'), style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.warning)),
            ]),
            const SizedBox(height: 4),
            Text('"${c.transcript}"', style: const TextStyle(fontSize: 16)),
            if (c.lines.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${c.lines.length} product lines detected — check each photo, quantity, unit, rate and total below.',
                  style: const TextStyle(color: AppColors.blue, fontWeight: FontWeight.w800, fontSize: 11),
                ),
              ),
            if (c.possibleDuplicate)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(context.t('dup_warning'), style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w700)),
              ),
            for (final n in c.notes)
              Padding(padding: const EdgeInsets.only(top: 4), child: Text('• $n', style: const TextStyle(fontSize: 13, color: AppColors.textMuted))),
            const SizedBox(height: 4),
            Text(context.t('check_highlighted'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ]),
        ),
      );

  Widget _typeChips(BuildContext context) {
    final missing = c.type == null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        borderColor: missing ? AppColors.error : (c.flags.contains(DraftField.type) ? AppColors.warning : AppColors.border),
        color: missing ? AppColors.errorBg : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.t(missing ? 'choose_type' : 'entry_type'), style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final t in (c.typeOptions.isNotEmpty ? c.typeOptions : _confirmTypes))
              ChoiceChip(label: Text(context.t(t.labelKey)), selected: c.type == t, onSelected: (_) => c.setType(t)),
          ]),
        ]),
      ),
    );
  }

  Widget _partyTile(BuildContext context, TxnType t) {
    final isCustomer = t.partyKind == PartyKind.customer;
    final flagged = c.flags.contains(DraftField.party);
    final partySuggestions = c.partySuggestions
        .where((s) => s.partyKind == null || s.partyKind == t.partyKind)
        .toList();
    return Panel(
      borderColor: flagged ? AppColors.warning : AppColors.border,
      color: flagged ? AppColors.warningBg : null,
      onTap: _pickParty,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(isCustomer ? Icons.person_outline : Icons.local_shipping_outlined, color: AppColors.blue),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(isCustomer ? 'Customer' : 'Supplier', style: const TextStyle(fontSize: 10, color: AppColors.textMuted, fontWeight: FontWeight.w700)),
              Text(
                c.partyName ?? context.t(isCustomer ? 'walk_in' : 'select_supplier'),
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.partyName == null ? AppColors.textMuted : AppColors.text),
              ),
              if (c.partyId == null && c.partyName != null)
                const Text('Heard from voice — choose the correct saved account below.', style: TextStyle(fontSize: 10, color: AppColors.warning, fontWeight: FontWeight.w700)),
            ]),
          ),
          IconButton(tooltip: 'Choose account', icon: const Icon(Icons.edit_outlined), onPressed: _pickParty),
          if (c.partyId != null)
            IconButton(tooltip: 'Clear account', icon: const Icon(Icons.close), onPressed: () => c.setParty(null, null)),
        ]),
        if (partySuggestions.isNotEmpty) ...[
          const SizedBox(height: 5),
          const Text('Possible matches', style: TextStyle(fontSize: 10, color: AppColors.textMuted, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Wrap(spacing: 7, runSpacing: 4, children: [
            for (final suggestion in partySuggestions)
              ActionChip(
                label: Text(suggestion.name),
                onPressed: () => c.setParty(suggestion.id, suggestion.name, kind: suggestion.partyKind),
              ),
          ]),
        ],
      ]),
    );
  }

  Widget _searchBox(BuildContext context) {
    final repo = ref.watch(productRepositoryProvider);
    final show = _focus.hasFocus || _search.text.isNotEmpty;
    return Column(children: [
      Row(children: [
        Expanded(
          child: TextField(
            controller: _search,
            focusNode: _focus,
            decoration: fieldDecoration(context.t('search_product'), suffixIcon: const Icon(Icons.search)),
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filled(
          tooltip: context.t('scan'),
          style: IconButton.styleFrom(minimumSize: const Size(52, 52), backgroundColor: AppColors.blue),
          onPressed: _scan,
          icon: const Icon(Icons.qr_code_scanner),
        ),
      ]),
      if (show)
        StreamBuilder<List<ProductRow>>(
          stream: repo.watchList(query: _search.text, limit: 8),
          builder: (context, snap) {
            final rows = snap.data ?? const <ProductRow>[];
            if (rows.isEmpty) {
              return Padding(
                padding: const EdgeInsets.all(12),
                child: Text(context.t('no_products'), style: const TextStyle(color: AppColors.textMuted)),
              );
            }
            return Container(
              margin: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(color: Colors.white, border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(14), boxShadow: [BoxShadow(color: AppColors.navy.withAlpha(8), blurRadius: 12, offset: const Offset(0, 4))]),
              child: Column(children: [
                for (final p in rows)
                  ListTile(
                    dense: true,
                    title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('${context.t('stock')}: ${Qty.format(p.stockMilli)} ${p.baseUnit}',
                        style: TextStyle(color: p.stockMilli <= 0 ? AppColors.error : AppColors.textMuted)),
                    trailing: p.defaultUnit == null ? null : Text('${Money.format(p.defaultUnit!.salePricePaise, trimZeros: true)}/${p.defaultUnit!.name}'),
                    onTap: () => _addProduct(p),
                  ),
              ]),
            );
          },
        ),
    ]);
  }

  Widget _lineCard(BuildContext context, CartLine l, TxnType t) {
    final noProduct = !l.hasProduct;
    final noRate = t.isMoney && (l.ratePaise ?? 0) <= 0;
    final noQty = l.qtyMilli <= 0;
    final flagged = l.flags.isNotEmpty;
    final border = (noProduct || noRate || noQty) ? AppColors.error : (flagged ? AppColors.warning : AppColors.border);
    final bg = (noProduct || noRate || noQty) ? AppColors.errorBg : (flagged ? AppColors.warningBg : Colors.white);
    return Panel(
      borderColor: border,
      color: bg,
      onTap: noProduct ? () => _pickForLine(l) : () => _edit(l),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (!noProduct)
            FutureBuilder<Uint8List?>(
              future: _productImageFuture(l.productId!),
              builder: (context, snap) => Container(
                width: 58,
                height: 58,
                margin: const EdgeInsets.only(right: 10),
                decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(12)),
                clipBehavior: Clip.antiAlias,
                child: snap.data == null
                    ? const Icon(Icons.inventory_2_outlined, color: AppColors.textMuted)
                    : Image.memory(snap.data!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined)),
              ),
            ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                noProduct ? context.t('select_product') : l.productName,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: noProduct ? AppColors.error : AppColors.text),
              ),
              const SizedBox(height: 3),
              Text(noQty ? context.t('qty_missing') : 'Quantity: ${Qty.format(l.qtyMilli)} ${l.unit.name}',
                style: TextStyle(color: noQty ? AppColors.error : AppColors.textMuted, fontWeight: FontWeight.w600)),
              if (t.needsRate)
                Text(noRate ? context.t('rate_missing') : 'Rate: ${Money.format(l.ratePaise!, trimZeros: true)} / ${l.unit.name}',
                  style: TextStyle(color: noRate ? AppColors.error : AppColors.textMuted, fontSize: 12)),
              if (!noProduct && !noQty && !noRate)
                Text('Line total: ${Money.format(l.grossPaise)}', style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.navy, fontSize: 13)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (t.needsRate && !noRate) MoneyText(l.grossPaise, size: 16),
            TextButton.icon(onPressed: noProduct ? () => _pickForLine(l) : () => _edit(l), icon: const Icon(Icons.edit_outlined, size: 14), label: const Text('Edit')),
          ]),
        ]),
        if (!noProduct && t == TxnType.purchaseReturn) _purchaseReturnLotPicker(context, l),
        if (!noProduct && t == TxnType.saleReturn) _saleReturnLotPicker(context, l),
        if (!noProduct && !noQty)
          Row(children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () {
                final next = l.qtyMilli - 1000;
                if (next <= 0) {
                  c.removeLine(l.id);
                } else {
                  l.qtyMilli = next;
                  c.touch();
                }
              },
              icon: const Icon(Icons.remove_circle_outline),
            ),
            Text(Qty.format(l.qtyMilli), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () {
                l.qtyMilli += 1000;
                c.touch();
              },
              icon: const Icon(Icons.add_circle_outline),
            ),
            const Spacer(),
            IconButton(visualDensity: VisualDensity.compact, onPressed: () => c.removeLine(l.id), icon: const Icon(Icons.delete_outline, color: AppColors.textMuted)),
          ]),
        if (noProduct && (l.productSuggestions.isNotEmpty || c.productSuggestions.isNotEmpty)) ...[
          const SizedBox(height: 6),
          Text(context.t('did_you_mean'), style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
          Wrap(spacing: 8, children: [
            for (final s in (l.productSuggestions.isNotEmpty ? l.productSuggestions : c.productSuggestions))
              ActionChip(
                label: Text(s.name),
                onPressed: () async {
                  final row = await ref.read(productRepositoryProvider).getRow(s.id);
                  if (row != null) await _setLineProduct(l, row);
                },
              ),
          ]),
        ],
        if (!noProduct && l.ambiguousAmountPaise != null && l.ratePaise == null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${context.t('amount_heard')}: ${Money.format(l.ambiguousAmountPaise!, trimZeros: true)} - ${context.t('tap_to_choose')}',
                style: const TextStyle(color: AppColors.warning, fontWeight: FontWeight.w700)),
          ),
      ]),
    );
  }

  Widget _purchaseReturnLotPicker(BuildContext context, CartLine line) {
    final supplierId = c.partyId;
    if (supplierId == null) {
      return const Padding(
        padding: EdgeInsets.only(top: 10),
        child: Text('Choose the supplier first, then select the original purchase lot.',
            style: TextStyle(color: AppColors.warning, fontSize: 12, fontWeight: FontWeight.w700)),
      );
    }
    final repo = ref.read(productRepositoryProvider);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: StreamBuilder<List<BatchRow>>(
        stream: repo.watchSupplierBatches(supplierId),
        builder: (context, snap) {
          if (snap.hasError) {
            return Text('Could not load supplier lots: ${snap.error}',
                style: const TextStyle(color: AppColors.error, fontSize: 12));
          }
          if (!snap.hasData) {
            return const LinearProgressIndicator(minHeight: 2);
          }
          final lots = snap.data!.where((lot) => lot.productId == line.productId).toList();
          if (lots.isEmpty) {
            if (line.batchId != null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!context.mounted) return;
                line.batchId = null;
                line.batchNo = null;
                c.touch();
              });
            }
            return const Text('This supplier has no remaining original lot for this product.',
                style: TextStyle(color: AppColors.error, fontSize: 12, fontWeight: FontWeight.w700));
          }
          BatchRow? selected;
          for (final lot in lots) {
            if (lot.id == line.batchId) { selected = lot; break; }
          }
          if (line.batchId != null && selected == null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!context.mounted) return;
              line.batchId = null;
              line.batchNo = null;
              c.touch();
            });
          }
          final requestedBaseMilli = (line.qtyMilli * line.unit.factorMilli + 500) ~/ 1000;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            DropdownButtonFormField<String>(
              initialValue: selected?.id,
              isExpanded: true,
              decoration: fieldDecoration('Original supplier batch'),
              hint: const Text('Select the batch to return'),
              items: [
                for (final lot in lots)
                  DropdownMenuItem<String>(
                    value: lot.id,
                    child: Text(
                      '${lot.batchNo} • ${Qty.format(lot.balanceMilli)} ${lot.baseUnit} left${lot.expiry == null ? '' : ' • exp ${Fmt.date(lot.expiry!)}'}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (id) {
                BatchRow? chosen;
                for (final lot in lots) {
                  if (lot.id == id) { chosen = lot; break; }
                }
                line.batchId = chosen?.id;
                line.batchNo = chosen?.batchNo;
                c.touch();
              },
            ),
            if (selected != null) ...[
              const SizedBox(height: 4),
              Text(
                'Available to return: ${Qty.format(selected.balanceMilli)} ${selected.baseUnit} • Purchase rate ${Money.format(selected.unitCostPaise, trimZeros: true)}/${selected.baseUnit}',
                style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
              ),
              if (requestedBaseMilli > selected.balanceMilli)
                const Text('Return quantity exceeds this batch balance. Edit the quantity or choose another lot.',
                    style: TextStyle(color: AppColors.error, fontSize: 11, fontWeight: FontWeight.w700)),
            ],
          ]);
        },
      ),
    );
  }

  Widget _saleReturnLotPicker(BuildContext context, CartLine line) {
    final customerId = c.partyId;
    if (customerId == null) {
      return const Padding(
        padding: EdgeInsets.only(top: 10),
        child: Text('Choose the customer whose original sale is being returned.',
            style: TextStyle(color: AppColors.warning, fontSize: 12, fontWeight: FontWeight.w700)),
      );
    }
    final productId = line.productId;
    if (productId == null) return const SizedBox.shrink();
    final key = '$customerId:$productId';
    final repo = ref.read(productRepositoryProvider);
    final future = _saleReturnLotsFutures.putIfAbsent(
      key,
      () => repo.getSaleReturnBatches(customerId, productId),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: FutureBuilder<List<ReturnableSaleBatchRow>>(
        future: future,
        builder: (context, snap) {
          if (snap.hasError) {
            return Text('Could not load original sale lots: ${snap.error}',
                style: const TextStyle(color: AppColors.error, fontSize: 12));
          }
          if (!snap.hasData) return const LinearProgressIndicator(minHeight: 2);
          final lots = snap.data!.where((lot) => lot.returnableMilli > 0).toList();
          if (lots.isEmpty) {
            if (line.batchId != null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!context.mounted) return;
                line.batchId = null;
                line.batchNo = null;
                c.touch();
              });
            }
            return const Text('No returnable quantity from this customer’s original sales.',
                style: TextStyle(color: AppColors.error, fontSize: 12, fontWeight: FontWeight.w700));
          }

          ReturnableSaleBatchRow? selected;
          for (final lot in lots) {
            if (lot.id == line.batchId) {
              selected = lot;
              break;
            }
          }
          if (line.batchId != null && selected == null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!context.mounted) return;
              line.batchId = null;
              line.batchNo = null;
              c.touch();
            });
          }
          final requestedBaseMilli = (line.qtyMilli * line.unit.factorMilli + 500) ~/ 1000;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            DropdownButtonFormField<String>(
              initialValue: selected?.id,
              isExpanded: true,
              decoration: fieldDecoration('Original customer sale lot'),
              hint: const Text('Select the original sold batch'),
              items: [
                for (final lot in lots)
                  DropdownMenuItem<String>(
                    value: lot.id,
                    child: Text(
                      '${lot.batchNo} • ${Qty.format(lot.returnableMilli)} ${lot.baseUnit} returnable • ${lot.supplierName ?? 'Opening/other stock'}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (id) {
                ReturnableSaleBatchRow? chosen;
                for (final lot in lots) {
                  if (lot.id == id) {
                    chosen = lot;
                    break;
                  }
                }
                line.batchId = chosen?.id;
                line.batchNo = chosen?.batchNo;
                c.touch();
              },
            ),
            if (selected != null) ...[
              const SizedBox(height: 5),
              Text(
                'Original sale: ${Fmt.date(selected.saleAt)} • Sold ${Qty.format(selected.soldMilli)} ${selected.baseUnit} • Already returned ${Qty.format(selected.returnedMilli)} ${selected.baseUnit}',
                style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
              ),
              Text(
                'Source: ${selected.supplierName ?? 'Opening/other stock'}${selected.purchaseInvoice == null ? '' : ' • ${selected.purchaseInvoice}'} • Returnable ${Qty.format(selected.returnableMilli)} ${selected.baseUnit} • Original cost ${Money.format(selected.unitCostPaise, trimZeros: true)}/${selected.baseUnit}',
                style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
              ),
              if (requestedBaseMilli > selected.returnableMilli)
                const Padding(
                  padding: EdgeInsets.only(top: 3),
                  child: Text('Return quantity is more than this customer bought from the selected lot. Reduce quantity or choose another lot.',
                      style: TextStyle(color: AppColors.error, fontSize: 11, fontWeight: FontWeight.w700)),
                ),
            ],
          ]);
        },
      ),
    );
  }

  Widget _totalsPanel(BuildContext context, Totals totals) => Panel(
        child: Column(children: [
          LabelValue(context.t('subtotal'), Money.format(totals.subtotal)),
          InkWell(
            onTap: () async {
              final v = await _askAmount(context.t('discount'), c.discountPaise);
              if (v != null) {
                c.discountPaise = v;
                c.touch();
              }
            },
            child: LabelValue(context.t('discount'), c.discountPaise > 0 ? '- ${Money.format(c.discountPaise)}' : context.t('tap_to_add')),
          ),
          if (totals.tax > 0) LabelValue(context.t('gst'), Money.format(totals.tax)),
          const Divider(),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(context.t('total'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            MoneyText(totals.total, size: 24),
          ]),
        ]),
      );

  Widget _paymentPanel(BuildContext context, TxnType t, int total) {
    final paid = c.effectivePaid(total);
    final balance = total - paid;
    final labelKey = switch (t) {
      TxnType.sale => 'received_now',
      TxnType.purchase => 'paid_now',
      TxnType.saleReturn => 'refund_given',
      _ => 'refund_received',
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final m in [PayMode.cash, PayMode.upi, PayMode.card])
              ChoiceChip(
                label: Text(context.t(m.labelKey)),
                selected: paid > 0 && c.payMode == m,
                onSelected: (_) {
                  c.payMode = m;
                  if (c.paidPaise == 0) c.paidPaise = null;
                  c.touch();
                },
              ),
            ChoiceChip(
              label: Text(context.t(t == TxnType.sale ? 'udhar' : 'unpaid')),
              selected: paid == 0,
              selectedColor: AppColors.warningBg,
              onSelected: (_) {
                c.paidPaise = 0;
                c.touch();
              },
            ),
          ]),
          const SizedBox(height: 8),
          InkWell(
            onTap: () async {
              final v = await _askAmount(context.t(labelKey), paid);
              if (v != null) {
                c.paidPaise = v >= total ? null : v;
                c.touch();
              }
            },
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('${context.t(labelKey)}  ✎', style: const TextStyle(fontWeight: FontWeight.w600)),
              MoneyText(paid, size: 18, color: AppColors.emerald),
            ]),
          ),
          if (balance > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(context.t(t == TxnType.sale ? 'balance_udhar' : 'balance'), style: const TextStyle(color: AppColors.warning, fontWeight: FontWeight.w700)),
                MoneyText(balance, size: 18, color: AppColors.warning),
              ]),
            ),
          if (balance > 0 && c.partyId == null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(context.t(t.partyKind == PartyKind.supplier ? 'err_party_supplier' : 'err_party_credit'),
                  style: const TextStyle(color: AppColors.error, fontSize: 13, fontWeight: FontWeight.w600)),
            ),
        ]),
      ),
    );
  }

  Widget _ackTile(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Panel(
          color: AppColors.warningBg,
          borderColor: AppColors.warning,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: c.acknowledged,
            onChanged: (v) {
              c.acknowledged = v ?? false;
              c.touch();
            },
            title: Text(context.t('ack_checked'), style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ),
      );

  Widget _bottomBar(BuildContext context, AppSettings s, Totals totals, TxnType? t, {required bool isDraft}) {
    final ready = t != null && c.lines.isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: AppColors.border))),
      child: SafeArea(
        top: false,
        child: Row(children: [
          if (t?.isMoney ?? false)
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${c.lines.length} ${context.t('items')}', style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                MoneyText(totals.total, size: 22),
              ]),
            )
          else
            Expanded(child: Text('${c.lines.length} ${context.t('items')}', style: const TextStyle(fontWeight: FontWeight.w700))),
          SizedBox(
            width: 190,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.emerald, minimumSize: const Size(100, 56)),
              onPressed: (!ready || _saving) ? null : () => _save(s),
              child: _saving
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(isDraft
                      ? 'Confirm & save ${((t?.isMoney ?? false) ? 'bill' : 'entry')}'
                      : context.t((t?.isMoney ?? false) ? 'save_bill' : 'save_entry')),
            ),
          ),
        ]),
      ),
    );
  }
}
