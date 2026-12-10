import 'dart:math' as math;

import '../../data/db/app_database.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import 'devanagari.dart';

class VocabProduct {
  VocabProduct({
    required this.id,
    required this.name,
    required this.baseUnit,
    required this.units,
    this.aliases = const [],
  });

  final String id;
  final String name;
  final String baseUnit;
  final List<UnitOption> units;
  final List<String> aliases;
}

class VocabWarehouse {
  VocabWarehouse({required this.id, required this.name, this.aliases = const []});
  final String id;
  final String name;
  final List<String> aliases;
}

class VocabParty {
  VocabParty({
    required this.id,
    required this.name,
    required this.kind,
    this.aliases = const [],
  });

  final String id;
  final String name;
  final PartyKind kind;
  final List<String> aliases;
}

class AliasEntry<T> {
  AliasEntry(this.item, this.text, this.norm, this.phon, this.weight);
  final T item;
  final String text;
  final String norm;
  final String phon;
  final double weight;
}

class AliasMatch<T> {
  AliasMatch(this.item, this.score, this.alias);
  final T item;
  final double score;
  final String alias;
}

/// Alias lookup: exact spelling, same sound (phonetic key), then near sound.
class AliasIndex<T> {
  final List<AliasEntry<T>> all = [];
  final Map<String, List<AliasEntry<T>>> byNorm = {};
  final Map<String, List<AliasEntry<T>>> byPhon = {};

  void add(T item, String text, {double weight = 1.0}) {
    final norm = Deva.compareKey(text);
    if (norm.isEmpty) return;
    final e = AliasEntry<T>(item, text, norm, Phonetics.key(text), weight);
    all.add(e);
    (byNorm[norm] ??= []).add(e);
    if (e.phon.isNotEmpty) (byPhon[e.phon] ??= []).add(e);
  }

  List<AliasMatch<T>> lookup(String norm, String phon, {double min = 0.6}) {
    final best = <T, AliasMatch<T>>{};
    void offer(AliasEntry<T> e, double base) {
      final s = base * e.weight;
      if (s < min) return;
      final cur = best[e.item];
      if (cur == null || s > cur.score) best[e.item] = AliasMatch<T>(e.item, s, e.text);
    }

    for (final e in byNorm[norm] ?? <AliasEntry<T>>[]) {
      offer(e, 1.0);
    }
    if (phon.length >= 2) {
      // Very short sound keys (like "ar" for urea) collide easily, so they never reach
      // the auto-accept score: the user has to confirm them.
      final base = phon.length >= 3 ? 0.92 : 0.8;
      for (final e in byPhon[phon] ?? <AliasEntry<T>>[]) {
        offer(e, base);
      }
    }
    final haveStrong = best.values.any((m) => m.score >= 0.9);
    if (!haveStrong && phon.length >= 4) {
      for (final e in all) {
        if ((e.phon.length - phon.length).abs() > 2) continue;
        final maxLen = math.max(e.phon.length, phon.length);
        if (maxLen < 4) continue;
        final d = Phonetics.distance(e.phon, phon, cap: 2);
        if (d <= 1) {
          offer(e, 0.8);
        } else if (d == 2 && maxLen >= 7) {
          offer(e, 0.7);
        }
      }
    }
    final list = best.values.toList()..sort((a, b) => b.score.compareTo(a.score));
    return list;
  }
}

/// Shop-specific vocabulary: product names + aliases, customers, suppliers.
class VoiceVocabulary {
  VoiceVocabulary(this.products, this.customers, this.suppliers, {this.warehouses = const []}) {
    for (final p in products) {
      _productIndex.add(p, p.name);
      for (final a in p.aliases) {
        _productIndex.add(p, a);
      }
      // single words of the product name are weaker aliases ("DAP 18-46-0" -> "dap")
      final words = p.name.split(RegExp(r'[\s()\-/,]+'));
      if (words.length > 1) {
        for (final w in words) {
          if (w.length >= 3 && !RegExp(r'^\d').hasMatch(w)) {
            _productIndex.add(p, w, weight: 0.85);
          }
        }
      }
    }
    for (final c in customers) {
      _customerIndex.add(c, c.name);
      for (final a in c.aliases) {
        _customerIndex.add(c, a);
      }
    }
    for (final s in suppliers) {
      _supplierIndex.add(s, s.name);
      for (final a in s.aliases) {
        _supplierIndex.add(s, a);
      }
    }
    for (final w in warehouses) {
      _warehouseIndex.add(w, w.name);
      for (final a in w.aliases) {
        _warehouseIndex.add(w, a);
      }
    }
  }

  final List<VocabProduct> products;
  final List<VocabParty> customers;
  final List<VocabParty> suppliers;
  final List<VocabWarehouse> warehouses;

  final AliasIndex<VocabProduct> _productIndex = AliasIndex();
  final AliasIndex<VocabParty> _customerIndex = AliasIndex();
  final AliasIndex<VocabParty> _supplierIndex = AliasIndex();
  final AliasIndex<VocabWarehouse> _warehouseIndex = AliasIndex();

  AliasIndex<VocabProduct> get productIndex => _productIndex;
  AliasIndex<VocabParty> get customerIndex => _customerIndex;
  AliasIndex<VocabParty> get supplierIndex => _supplierIndex;
  AliasIndex<VocabWarehouse> get warehouseIndex => _warehouseIndex;

  VocabProduct? productById(String id) {
    for (final p in products) {
      if (p.id == id) return p;
    }
    return null;
  }

  static List<String> splitAliases(String raw) => raw
      .split(RegExp(r'[,;\n]'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  static Future<VoiceVocabulary> load(AppDatabase db) async {
    final prods = await (db.select(db.products)..where((p) => p.isActive.equals(true))).get();
    final units = await db.select(db.productUnits).get();
    final unitsBy = <String, List<ProductUnit>>{};
    for (final u in units) {
      (unitsBy[u.productId] ??= []).add(u);
    }
    final vp = <VocabProduct>[];
    for (final p in prods) {
      final us = (unitsBy[p.id] ?? [])..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      if (us.isEmpty) continue;
      vp.add(VocabProduct(
        id: p.id,
        name: p.name,
        baseUnit: p.baseUnit,
        aliases: splitAliases(p.aliases),
        units: [
          for (final u in us)
            UnitOption(
              name: u.name,
              factorMilli: u.factorMilli,
              salePricePaise: u.salePricePaise,
              costPricePaise: u.costPricePaise,
              isDefault: u.isDefault,
            )
        ],
      ));
    }
    final cs = await (db.select(db.customers)..where((c) => c.isActive.equals(true))).get();
    final ss = await (db.select(db.suppliers)..where((c) => c.isActive.equals(true))).get();
    final ws = await db.customSelect(
      'SELECT id,name,aliases FROM warehouses WHERE is_active=1 ORDER BY name COLLATE NOCASE',
    ).get();
    return VoiceVocabulary(
      vp,
      [
        for (final c in cs)
          VocabParty(id: c.id, name: c.name, kind: PartyKind.customer, aliases: splitAliases(c.aliases))
      ],
      [
        for (final s in ss)
          VocabParty(id: s.id, name: s.name, kind: PartyKind.supplier, aliases: splitAliases(s.aliases))
      ],
      warehouses: [
        for (final w in ws)
          VocabWarehouse(id: w.read<String>('id'), name: w.read<String>('name'), aliases: splitAliases(w.read<String>('aliases')))
      ],
    );
  }

  /// Names to bias the speech engine towards (product, customer and supplier names).
  List<String> keywordsForAsr({int max = 40}) {
    final out = <String>[];
    void add(String s) {
      final t = s.trim();
      if (t.isNotEmpty && !out.contains(t)) out.add(t);
    }

    for (final p in products) {
      add(p.name);
      p.aliases.forEach(add);
      if (out.length >= max) break;
    }
    for (final c in customers) {
      add(c.name);
      if (out.length >= max) break;
    }
    for (final s in suppliers) {
      add(s.name);
      s.aliases.forEach(add);
      if (out.length >= max) break;
    }
    for (final w in warehouses) {
      add(w.name);
      w.aliases.forEach(add);
      if (out.length >= max) break;
    }
    return out.take(max).toList();
  }
}
