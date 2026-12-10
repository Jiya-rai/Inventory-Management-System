import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;

import '../../application/transaction_engine.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/ids.dart';
import '../../core/utils/money.dart';
import '../../core/utils/qty.dart';
import '../../core/widgets/common.dart';
import '../../data/db/app_database.dart';
import '../../data/db/db_providers.dart';
import '../../data/repositories/product_repository.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../voice/nlp/seed_aliases.dart';

class _UnitRow {
  _UnitRow({String name = '', String factor = '1', String sale = '', String cost = '', this.isDefault = false})
      : name = TextEditingController(text: name),
        factor = TextEditingController(text: factor),
        sale = TextEditingController(text: sale),
        cost = TextEditingController(text: cost);

  final TextEditingController name;
  final TextEditingController factor;
  final TextEditingController sale;
  final TextEditingController cost;
  bool isDefault;

  void dispose() {
    name.dispose();
    factor.dispose();
    sale.dispose();
    cost.dispose();
  }
}

class _PhotoErrorTile extends StatelessWidget {
  const _PhotoErrorTile();

  @override
  Widget build(BuildContext context) => Container(
        color: AppColors.blueBg,
        alignment: Alignment.center,
        child: const Icon(Icons.broken_image_outlined, color: AppColors.textMuted),
      );
}

class ProductEditScreen extends ConsumerStatefulWidget {
  const ProductEditScreen({super.key, this.productId, this.initialName});
  final String? productId;
  final String? initialName;

  @override
  ConsumerState<ProductEditScreen> createState() => _ProductEditScreenState();
}

class _ProductEditScreenState extends ConsumerState<ProductEditScreen> {
  final _name = TextEditingController();
  final _aliases = TextEditingController();
  final _barcode = TextEditingController();
  final _baseUnit = TextEditingController(text: 'kg');
  final _lowStock = TextEditingController();
  final _openQty = TextEditingController();
  final _openBatch = TextEditingController();
  DateTime? _openExpiry;
  String? _categoryId;
  int _gstBps = 0;
  final List<_UnitRow> _units = [];
  int _openUnitIdx = 0;
  bool _loaded = false;
  bool _saving = false;
  String? _savedId;
  String? _error;
  Uint8List? _photoBytes;
  bool _photoChanged = false;
  bool _photoRemoved = false;

  bool get _isEdit => widget.productId != null;

  @override
  void initState() {
    super.initState();
    if (_isEdit) {
      _load();
    } else {
      _name.text = widget.initialName ?? '';
      _units.add(_UnitRow(name: 'kg', factor: '1', isDefault: true));
      _loaded = true;
    }
  }

  Future<void> _load() async {
    final repo = ref.read(productRepositoryProvider);
    final p = await repo.getProduct(widget.productId!);
    final units = await repo.unitsOf(widget.productId!);
    final photo = await repo.imageBytesOf(widget.productId!);
    if (p == null || !mounted) return;
    setState(() {
      _photoBytes = photo;
      _name.text = p.name;
      _aliases.text = p.aliases;
      _barcode.text = p.barcode ?? '';
      _baseUnit.text = p.baseUnit;
      _lowStock.text = p.lowStockMilli > 0 ? Qty.format(p.lowStockMilli) : '';
      _categoryId = p.categoryId;
      _gstBps = p.gstBps;
      for (final u in units) {
        _units.add(_UnitRow(
          name: u.name,
          factor: Qty.format(u.factorMilli),
          sale: u.salePricePaise == 0 ? '' : _plain(u.salePricePaise),
          cost: u.costPricePaise == 0 ? '' : _plain(u.costPricePaise),
          isDefault: u.isDefault,
        ));
      }
      _loaded = true;
    });
  }

  static String _plain(int paise) => Money.format(paise, symbol: false).replaceAll(',', '').replaceFirst(RegExp(r'\.00$'), '');

  @override
  void dispose() {
    for (final c in [_name, _aliases, _barcode, _baseUnit, _lowStock, _openQty, _openBatch]) {
      c.dispose();
    }
    for (final u in _units) {
      u.dispose();
    }
    super.dispose();
  }

  void _syncBaseUnitName() {
    for (final u in _units) {
      if ((Qty.parse(u.factor.text) ?? 0) == 1000) {
        u.name.text = _baseUnit.text.trim();
        break;
      }
    }
  }

  Future<void> _pickPhoto() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final picked = result.files.single;
      final raw = picked.bytes ?? (picked.path == null ? null : await File(picked.path!).readAsBytes());
      if (raw == null || raw.isEmpty) {
        setState(() => _error = 'Could not read the selected image');
        return;
      }
      final decoded = img.decodeImage(raw);
      if (decoded == null) {
        setState(() => _error = 'This image format could not be opened');
        return;
      }
      final oriented = img.bakeOrientation(decoded);
      final resized = oriented.width > 1280
          ? img.copyResize(oriented, width: 1280)
          : oriented;
      final jpeg = Uint8List.fromList(img.encodeJpg(resized, quality: 82));
      if (jpeg.lengthInBytes > 2 * 1024 * 1024) {
        setState(() => _error = 'Compressed product photo is still too large (over 2 MB)');
        return;
      }
      setState(() {
        _photoBytes = jpeg;
        _photoChanged = true;
        _photoRemoved = false;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Photo could not be added: $e');
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = context.t('name_required'));
      return;
    }
    _syncBaseUnitName();
    final units = <UnitOption>[];
    for (final u in _units) {
      final f = Qty.parse(u.factor.text);
      if (u.name.text.trim().isEmpty || f == null || f <= 0) {
        setState(() => _error = context.t('unit_invalid'));
        return;
      }
      units.add(UnitOption(
        name: u.name.text.trim(),
        factorMilli: f,
        salePricePaise: Money.parse(u.sale.text) ?? 0,
        costPricePaise: Money.parse(u.cost.text) ?? 0,
        isDefault: u.isDefault,
      ));
    }
    final input = ProductInput(
      id: widget.productId ?? _savedId,
      name: name,
      aliases: _aliases.text,
      barcode: _barcode.text,
      categoryId: _categoryId,
      baseUnit: _baseUnit.text.trim().isEmpty ? 'kg' : _baseUnit.text.trim(),
      gstBps: _gstBps,
      lowStockMilli: Qty.parse(_lowStock.text) ?? 0,
      units: units,
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final repository = ref.read(productRepositoryProvider);
      final id = await repository.save(input);
      _savedId = id;
      if (_photoChanged) {
        if (_photoRemoved || _photoBytes == null) {
          await repository.removeImage(id);
        } else {
          await repository.saveImageBytes(id, _photoBytes!);
        }
      }
      final openQty = Qty.parse(_openQty.text) ?? 0;
      if (!_isEdit && openQty > 0) {
        final u = units[_openUnitIdx.clamp(0, units.length - 1)];
        await ref.read(transactionEngineProvider).post(PostRequest(
              uuid: newId(),
              type: TxnType.opening,
              lines: [
                LineInput(
                  productId: id,
                  unitName: u.name,
                  unitFactorMilli: u.factorMilli,
                  qtyMilli: openQty,
                  ratePaise: u.costPricePaise,
                  batchNo: _openBatch.text.trim().isEmpty ? null : _openBatch.text.trim(),
                  expiry: _openExpiry,
                )
              ],
            ));
      }
      if (!mounted) return;
      toast(context, context.t('saved'));
      if (_isEdit) {
        context.pop();
      } else {
        context.pushReplacement('/product/$id');
      }
    } on ValidationError catch (e) {
      setState(() => _error = e.message);
    } on EngineException catch (e) {
      setState(() => _error = '${context.t('saved_but_stock_failed')}: ${e.message}');
    } catch (e) {
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _suggestAliases() {
    final s = SeedAliases.suggest(_name.text);
    if (s.isEmpty) {
      toast(context, context.t('no_suggestions'));
      return;
    }
    final existing = _aliases.text.split(RegExp(r'[,;\n]')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    for (final a in s) {
      if (!existing.contains(a)) existing.add(a);
    }
    setState(() => _aliases.text = existing.join(', '));
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(productRepositoryProvider);
    if (!_loaded) return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    return Scaffold(
      appBar: AppBar(title: Text(context.t(_isEdit ? 'edit_product' : 'add_product'))),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        Panel(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: SizedBox(
                width: 76,
                height: 76,
                child: _photoBytes == null
                    ? Container(color: AppColors.blueBg, child: const Icon(Icons.add_a_photo_outlined, size: 30, color: AppColors.blue))
                    : Image.memory(_photoBytes!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const _PhotoErrorTile()),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Product photo', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.navy)),
              const SizedBox(height: 3),
              const Text('Optional. Kept on this device and included in encrypted backups.', style: TextStyle(fontSize: 10, height: 1.3, color: AppColors.textMuted)),
              const SizedBox(height: 7),
              Wrap(spacing: 4, children: [
                TextButton.icon(
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 7)),
                  onPressed: _pickPhoto,
                  icon: const Icon(Icons.photo_library_outlined, size: 17),
                  label: Text(_photoBytes == null ? 'Add photo' : 'Change'),
                ),
                if (_photoBytes != null)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Remove photo',
                    onPressed: () => setState(() { _photoBytes = null; _photoChanged = true; _photoRemoved = true; }),
                    icon: const Icon(Icons.delete_outline, color: AppColors.error, size: 19),
                  ),
              ]),
            ])),
          ]),
        ),
        const SizedBox(height: 12),
        TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: fieldDecoration(context.t('product_name'))),
        const SizedBox(height: 12),
        TextField(
          controller: _aliases,
          maxLines: 1,
          decoration: fieldDecoration(context.t('voice_names'), hint: 'urea, यूरिया'),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: _suggestAliases, icon: const Icon(Icons.auto_fix_high, size: 18), label: Text(context.t('suggest_aliases'))),
        ),
        Card(
          elevation: 0,
          color: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.border)),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 13),
            childrenPadding: const EdgeInsets.fromLTRB(13, 0, 13, 13),
            title: const Text('Barcode (optional)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.navy)),
            subtitle: const Text('Add a barcode or scan the product label', style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
            children: [
              Row(children: [
                Expanded(child: TextField(controller: _barcode, decoration: fieldDecoration(context.t('barcode')))),
                const SizedBox(width: 8),
                IconButton.filled(
                  style: IconButton.styleFrom(minimumSize: const Size(52, 52), backgroundColor: AppColors.blue),
                  onPressed: () async {
                    final code = await context.push<String>('/scan');
                    if (code != null) setState(() => _barcode.text = code);
                  },
                  icon: const Icon(Icons.qr_code_scanner),
                ),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SectionTitle(context.t('category')),
        StreamBuilder<List<Category>>(
          stream: repo.watchCategories(),
          builder: (context, snap) {
            final cats = snap.data ?? const <Category>[];
            return Wrap(spacing: 8, runSpacing: 4, children: [
              for (final c in cats)
                ChoiceChip(label: Text(c.name), selected: _categoryId == c.id, onSelected: (_) => setState(() => _categoryId = _categoryId == c.id ? null : c.id)),
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: Text(context.t('add_new')),
                onPressed: () async {
                  final ctrl = TextEditingController();
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(ctx.t('category')),
                      content: TextField(controller: ctrl, autofocus: true, decoration: fieldDecoration(ctx.t('name'))),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.t('cancel'))),
                        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.t('save'))),
                      ],
                    ),
                  );
                  if (ok == true && ctrl.text.trim().isNotEmpty) {
                    final id = await repo.addCategory(ctrl.text);
                    setState(() => _categoryId = id);
                  }
                  ctrl.dispose();
                },
              ),
            ]);
          },
        ),
        SectionTitle(context.t('base_unit')),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final u in const ['kg', 'g', 'ltr', 'ml', 'pcs', 'pkt', 'box'])
            ChoiceChip(
              label: Text(u),
              selected: _baseUnit.text.trim() == u,
              onSelected: (_) => setState(() {
                _baseUnit.text = u;
                _syncBaseUnitName();
              }),
            ),
        ]),
        const SizedBox(height: 6),
        Text(context.t('base_unit_help'), style: const TextStyle(color: AppColors.textMuted, fontSize: 13)),
        SectionTitle(context.t('units_prices'), trailing: TextButton.icon(onPressed: () => setState(() => _units.add(_UnitRow(factor: '50'))), icon: const Icon(Icons.add), label: Text(context.t('add_unit')))),
        for (var i = 0; i < _units.length; i++) _unitCard(context, i),
        Card(
          elevation: 0,
          color: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.border)),
          child: ExpansionTile(
            initiallyExpanded: false,
            tilePadding: const EdgeInsets.symmetric(horizontal: 13),
            childrenPadding: const EdgeInsets.fromLTRB(13, 0, 13, 13),
            title: const Text('Tax & stock alerts', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.navy)),
            subtitle: const Text('GST rate and low-stock threshold', style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
            children: [
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final bps in const [0, 500, 1200, 1800, 2800])
                  ChoiceChip(label: Text('GST ${bps ~/ 100}%'), selected: _gstBps == bps, onSelected: (_) => setState(() => _gstBps = bps)),
              ]),
              const SizedBox(height: 12),
              TextField(
                controller: _lowStock,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: fieldDecoration('${context.t('low_stock_alert_at')} (${_baseUnit.text.trim()})'),
              ),
            ],
          ),
        ),
        if (!_isEdit) ...[
          const SizedBox(height: 8),
          Card(
            elevation: 0,
            color: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.border)),
            child: ExpansionTile(
              initiallyExpanded: false,
              tilePadding: const EdgeInsets.symmetric(horizontal: 13),
              childrenPadding: const EdgeInsets.fromLTRB(13, 0, 13, 13),
              title: Text(context.t('opening_stock'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.navy)),
              subtitle: const Text('Optional starting quantity, batch and expiry', style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
              children: [
                Text(context.t('opening_help'), style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: TextField(controller: _openQty, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: fieldDecoration(context.t('quantity')))),
                  const SizedBox(width: 10),
                  Expanded(child: DropdownButtonFormField<int>(
                    initialValue: _openUnitIdx.clamp(0, _units.length - 1).toInt(),
                    decoration: fieldDecoration('Unit'),
                    items: [for (var i = 0; i < _units.length; i++) DropdownMenuItem(value: i, child: Text(_units[i].name.text.isEmpty ? '?' : _units[i].name.text))],
                    onChanged: (v) => setState(() => _openUnitIdx = v ?? 0),
                  )),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: TextField(controller: _openBatch, decoration: fieldDecoration(context.t('batch_no')))),
                  const SizedBox(width: 10),
                  Expanded(child: OutlinedButton.icon(
                    icon: const Icon(Icons.event),
                    label: Text(_openExpiry == null ? context.t('expiry') : Fmt.date(_openExpiry!)),
                    onPressed: () async {
                      final now = DateTime.now();
                      final d = await showDatePicker(context: context, initialDate: now.add(const Duration(days: 365)), firstDate: DateTime(now.year - 1), lastDate: DateTime(now.year + 15));
                      if (d != null) setState(() => _openExpiry = DateTime(d.year, d.month, d.day));
                    },
                  )),
                ]),
              ],
            ),
          ),
        ],
        const SizedBox(height: 24),
      ]),
      bottomNavigationBar: AnimatedPadding(
        duration: const Duration(milliseconds: 160),
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: AppColors.border))),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Align(alignment: Alignment.centerLeft, child: Text(_error!, style: const TextStyle(color: AppColors.error, fontSize: 11, fontWeight: FontWeight.w700)))),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.emerald, minimumSize: const Size(double.infinity, 52)),
                onPressed: _saving ? null : _save,
                child: _saving ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(context.t('save')),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _unitCard(BuildContext context, int i) {
    final u = _units[i];
    final isBase = (Qty.parse(u.factor.text) ?? 0) == 1000;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        child: Column(children: [
          Row(children: [
            Expanded(flex: 3, child: TextField(controller: u.name, enabled: !isBase, decoration: fieldDecoration(context.t('unit_name')))),
            const SizedBox(width: 8),
            Expanded(
              flex: 3,
              child: TextField(
                controller: u.factor,
                enabled: !isBase,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: fieldDecoration('= ? ${_baseUnit.text.trim()}'),
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (_units.length > 1 && !isBase)
              IconButton(onPressed: () => setState(() {
                    _units.removeAt(i).dispose();
                    if (!_units.any((x) => x.isDefault)) _units.first.isDefault = true;
                    _openUnitIdx = 0;
                  }), icon: const Icon(Icons.delete_outline, color: AppColors.error)),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: TextField(controller: u.sale, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: fieldDecoration(context.t('sell_price'), prefixText: '₹ '))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: u.cost, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: fieldDecoration(context.t('cost_price'), prefixText: '₹ '))),
          ]),
          Align(
            alignment: Alignment.centerLeft,
            child: ChoiceChip(
              label: Text(context.t('default_unit')),
              selected: u.isDefault,
              onSelected: (_) => setState(() {
                for (final x in _units) {
                  x.isDefault = false;
                }
                u.isDefault = true;
              }),
            ),
          ),
        ]),
      ),
    );
  }
}
